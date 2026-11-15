-- =====================================================================
-- 03_analytics_views.sql : couche `analytics` (indicateurs métier)
-- Une vue enrichie par commande, source principale du dashboard Power BI.
-- Les délais sont calculés au niveau du jour (cf. docs/cadrage.md).
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS analytics;

DROP VIEW IF EXISTS analytics.orders_enriched CASCADE;
CREATE VIEW analytics.orders_enriched AS
WITH items_agg AS (
    SELECT
        order_id,
        COUNT(*)                   AS nb_items,
        SUM(price)                 AS revenue,        -- CA produits, frais de port exclus
        SUM(freight_value)         AS freight,
        COUNT(DISTINCT seller_id)  AS nb_sellers
    FROM clean.order_items
    GROUP BY order_id
)
SELECT
    o.order_id,
    c.customer_unique_id,
    c.state                                       AS customer_state,
    o.order_status,
    o.purchase_ts,
    o.purchase_ts::date                           AS purchase_date,
    DATE_TRUNC('month', o.purchase_ts)::date      AS purchase_month,
    o.is_sale,
    COALESCE(i.nb_items, 0)                       AS nb_items,
    i.revenue,
    i.freight,
    i.nb_sellers,
    o.has_valid_delivery,
    o.has_valid_carrier_date,
    o.estimated_date,
    -- Délai total (achat -> livraison), en jours
    CASE WHEN o.has_valid_delivery
         THEN o.delivered_ts::date - o.purchase_ts::date END                AS delivery_days,
    -- Retard : livré après la date estimée (comparaison au niveau du jour)
    CASE WHEN o.has_valid_delivery
         THEN o.delivered_ts::date > o.estimated_date END                   AS is_late,
    CASE WHEN o.has_valid_delivery
         THEN GREATEST(o.delivered_ts::date - o.estimated_date, 0) END      AS days_late,
    -- Décomposition du délai (H4) : côté vendeur puis côté transporteur
    CASE WHEN o.has_valid_delivery AND o.has_valid_carrier_date
         THEN o.carrier_ts::date - o.purchase_ts::date END                  AS seller_days,
    CASE WHEN o.has_valid_delivery AND o.has_valid_carrier_date
         THEN o.delivered_ts::date - o.carrier_ts::date END                 AS carrier_days,
    r.review_score
FROM clean.orders o
JOIN clean.customers c        ON c.customer_id = o.customer_id
LEFT JOIN items_agg i         ON i.order_id    = o.order_id
LEFT JOIN clean.order_reviews r ON r.order_id  = o.order_id;

-- =====================================================================
-- CONTRÔLES
-- =====================================================================

-- Une ligne par commande : attendu 99 092 pour les deux valeurs
SELECT COUNT(*) AS nb_lignes, COUNT(DISTINCT order_id) AS nb_commandes
FROM analytics.orders_enriched;

-- Taux de retard, délai moyen et note moyenne (livraisons valides)
SELECT
    COUNT(*)                                         AS livraisons,
    ROUND(100.0 * AVG(is_late::int), 1)              AS taux_retard_pct,
    ROUND(AVG(delivery_days), 1)                     AS delai_moyen_jours,
    ROUND(AVG(review_score), 2)                      AS note_moyenne
FROM analytics.orders_enriched
WHERE has_valid_delivery;

-- Première réponse à la question 4 : les retards font-ils chuter les notes ?
SELECT
    is_late,
    COUNT(*)                        AS nb_commandes,
    ROUND(AVG(review_score), 2)     AS note_moyenne
FROM analytics.orders_enriched
WHERE has_valid_delivery AND review_score IS NOT NULL
GROUP BY is_late
ORDER BY is_late;
