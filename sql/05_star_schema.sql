-- =====================================================================
-- 05_star_schema.sql : modèle en étoile pour Power BI (schéma `analytics`)
--   Faits      : fact_orders (grain commande), fact_order_items (grain article)
--   Dimensions : dim_date, dim_state, dim_product, dim_seller
-- =====================================================================

-- ---------------------------------------------------------------------
-- dim_date : un jour par ligne sur la période d'analyse
-- (les libellés en français des mois et jours sont à créer dans Power BI)
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS analytics.dim_date CASCADE;
CREATE VIEW analytics.dim_date AS
SELECT
    g.d::date                       AS date_key,
    EXTRACT(YEAR FROM g.d)::int     AS year,
    EXTRACT(QUARTER FROM g.d)::int  AS quarter,
    EXTRACT(MONTH FROM g.d)::int    AS month_number,
    TO_CHAR(g.d, 'YYYY-MM')         AS year_month,
    DATE_TRUNC('month', g.d)::date  AS month_start,
    EXTRACT(ISODOW FROM g.d)::int   AS iso_weekday      -- 1 = lundi
FROM generate_series(TIMESTAMP '2017-01-01', TIMESTAMP '2018-08-31', INTERVAL '1 day') AS g(d);

-- ---------------------------------------------------------------------
-- dim_state : États brésiliens et grandes régions
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS analytics.dim_state CASCADE;
CREATE VIEW analytics.dim_state AS
SELECT * FROM (VALUES
    ('AC', 'Nord'),        ('AP', 'Nord'),        ('AM', 'Nord'),        ('PA', 'Nord'),
    ('RO', 'Nord'),        ('RR', 'Nord'),        ('TO', 'Nord'),
    ('AL', 'Nord-Est'),    ('BA', 'Nord-Est'),    ('CE', 'Nord-Est'),    ('MA', 'Nord-Est'),
    ('PB', 'Nord-Est'),    ('PE', 'Nord-Est'),    ('PI', 'Nord-Est'),    ('RN', 'Nord-Est'),
    ('SE', 'Nord-Est'),
    ('DF', 'Centre-Ouest'), ('GO', 'Centre-Ouest'), ('MT', 'Centre-Ouest'), ('MS', 'Centre-Ouest'),
    ('ES', 'Sud-Est'),     ('MG', 'Sud-Est'),     ('RJ', 'Sud-Est'),     ('SP', 'Sud-Est'),
    ('PR', 'Sud'),         ('RS', 'Sud'),         ('SC', 'Sud')
) AS t(state_code, region);

-- ---------------------------------------------------------------------
-- dim_product et dim_seller
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS analytics.dim_product CASCADE;
CREATE VIEW analytics.dim_product AS
SELECT product_id, category_en, category_pt, weight_g, photos_qty
FROM clean.products;

DROP VIEW IF EXISTS analytics.dim_seller CASCADE;
CREATE VIEW analytics.dim_seller AS
SELECT seller_id, city AS seller_city, state AS seller_state
FROM clean.sellers;

-- ---------------------------------------------------------------------
-- fact_orders : une ligne par commande, avec les indicateurs d'analyse
--   promised_days          : délai promis à l'achat (jours)
--   delivery_margin_days   : date estimée - date de livraison (négatif = retard)
--   seller_missed_deadline : remise au transporteur après la date limite du vendeur
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS analytics.fact_orders CASCADE;
CREATE VIEW analytics.fact_orders AS
WITH limite AS (
    SELECT order_id, MAX(shipping_limit_ts) AS shipping_limit_ts
    FROM clean.order_items
    GROUP BY order_id
)
SELECT
    e.*,
    (e.estimated_date - e.purchase_date)                                   AS promised_days,
    CASE WHEN e.has_valid_delivery
         THEN e.estimated_date - c.delivered_ts::date END                  AS delivery_margin_days,
    CASE WHEN e.has_valid_delivery AND e.has_valid_carrier_date
              AND l.shipping_limit_ts IS NOT NULL
         THEN c.carrier_ts::date > l.shipping_limit_ts::date END           AS seller_missed_deadline,
    (e.review_score <= 2)                                                  AS is_low_score,
    (e.nb_items > 1)                                                       AS is_multi_item,
    (e.nb_sellers > 1)                                                     AS is_multi_seller
FROM analytics.orders_enriched e
JOIN clean.orders c    ON c.order_id = e.order_id
LEFT JOIN limite l     ON l.order_id = e.order_id;

-- ---------------------------------------------------------------------
-- fact_order_items : une ligne par article (CA par catégorie et vendeur)
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS analytics.fact_order_items CASCADE;
CREATE VIEW analytics.fact_order_items AS
SELECT
    i.order_id,
    i.order_item_id,
    i.product_id,
    i.seller_id,
    o.purchase_date,
    o.is_sale,
    i.price,
    i.freight_value
FROM clean.order_items i
JOIN analytics.orders_enriched o ON o.order_id = i.order_id;

-- =====================================================================
-- CONTRÔLES
-- =====================================================================
SELECT 'fact_orders' AS vue, COUNT(*) AS nb_lignes FROM analytics.fact_orders   -- attendu : 99 092
UNION ALL SELECT 'fact_order_items', COUNT(*) FROM analytics.fact_order_items   -- attendu : 112 279
UNION ALL SELECT 'dim_product',      COUNT(*) FROM analytics.dim_product        -- attendu : 32 951
UNION ALL SELECT 'dim_seller',       COUNT(*) FROM analytics.dim_seller         -- attendu : 3 095
UNION ALL SELECT 'dim_date',         COUNT(*) FROM analytics.dim_date           -- attendu : 608
UNION ALL SELECT 'dim_state',        COUNT(*) FROM analytics.dim_state;         -- attendu : 27

-- Réconciliation avec la requête D : 90 585 / 5 433 commandes, retard 5,6 % / 26,8 %
SELECT
    seller_missed_deadline,
    COUNT(*)                                AS nb_commandes,
    ROUND(100.0 * AVG(is_late::int), 1)     AS taux_retard_pct
FROM analytics.fact_orders
WHERE seller_missed_deadline IS NOT NULL
GROUP BY seller_missed_deadline
ORDER BY seller_missed_deadline;

-- Tous les États des clients existent dans dim_state : attendu 0
SELECT COUNT(*) AS etats_inconnus
FROM analytics.fact_orders f
LEFT JOIN analytics.dim_state s ON s.state_code = f.customer_state
WHERE s.state_code IS NULL;
