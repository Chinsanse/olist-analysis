-- =====================================================================
-- 02_clean.sql : création de la couche `clean` à partir de `raw`
-- Règles détaillées : docs/decisions_nettoyage.md
-- Période d'analyse : 2017-01-01 <= date d'achat < 2018-09-01
-- Principe : typer, filtrer, dédoublonner. Aucun indicateur métier ici
-- (retard, délai, CA...) : ils seront calculés en phase 4.
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS clean;

-- ---------------------------------------------------------------------
-- 1. orders
--    - types timestamp / date
--    - filtre sur la période d'analyse
--    - deux indicateurs de qualité, sans supprimer de lignes
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.orders CASCADE;
CREATE TABLE clean.orders AS
SELECT
    order_id,
    customer_id,
    order_status,
    order_purchase_timestamp::timestamp             AS purchase_ts,
    order_approved_at::timestamp                    AS approved_ts,
    order_delivered_carrier_date::timestamp         AS carrier_ts,
    order_delivered_customer_date::timestamp        AS delivered_ts,
    order_estimated_delivery_date::timestamp::date  AS estimated_date,
    -- vente retenue pour le CA et le nombre de commandes
    -- ('created' exclu : les 5 commandes concernées n'ont aucun article)
    (order_status NOT IN ('canceled', 'unavailable', 'created'))  AS is_sale,
    -- livraison exploitable pour délais, retards et notes
    (order_status = 'delivered'
        AND order_delivered_customer_date IS NOT NULL
        AND order_delivered_customer_date::timestamp >= order_purchase_timestamp::timestamp
    )                                               AS has_valid_delivery,
    -- remise au transporteur exploitable pour décomposer le délai (H4) :
    -- présente, après l'achat et avant la livraison client
    (order_delivered_carrier_date IS NOT NULL
        AND order_delivered_carrier_date::timestamp >= order_purchase_timestamp::timestamp
        AND (order_delivered_customer_date IS NULL
             OR order_delivered_carrier_date::timestamp <= order_delivered_customer_date::timestamp)
    )                                               AS has_valid_carrier_date
FROM raw.orders
WHERE order_purchase_timestamp::timestamp >= DATE '2017-01-01'
  AND order_purchase_timestamp::timestamp <  DATE '2018-09-01';

ALTER TABLE clean.orders ADD PRIMARY KEY (order_id);

-- ---------------------------------------------------------------------
-- 2. order_items : types, montants en numeric, commandes de la période
--    (les frais de port à 0 sont conservés : livraison gratuite)
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.order_items CASCADE;
CREATE TABLE clean.order_items AS
SELECT
    i.order_id,
    i.order_item_id,
    i.product_id,
    i.seller_id,
    i.shipping_limit_date::timestamp  AS shipping_limit_ts,
    i.price::numeric(10, 2)           AS price,
    i.freight_value::numeric(10, 2)   AS freight_value
FROM raw.order_items i
JOIN clean.orders o ON o.order_id = i.order_id;

ALTER TABLE clean.order_items ADD PRIMARY KEY (order_id, order_item_id);

-- ---------------------------------------------------------------------
-- 3. order_payments : aucune ligne supprimée (usage limité à l'analyse
--    des modes de paiement, pas au calcul du CA)
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.order_payments CASCADE;
CREATE TABLE clean.order_payments AS
SELECT
    p.order_id,
    p.payment_sequential,
    p.payment_type,
    p.payment_installments,
    p.payment_value::numeric(10, 2)  AS payment_value
FROM raw.order_payments p
JOIN clean.orders o ON o.order_id = p.order_id;

ALTER TABLE clean.order_payments ADD PRIMARY KEY (order_id, payment_sequential);

-- ---------------------------------------------------------------------
-- 4. order_reviews : un seul avis par commande, le plus récent
--    (départage déterministe en cas d'égalité de date)
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.order_reviews CASCADE;
CREATE TABLE clean.order_reviews AS
SELECT DISTINCT ON (r.order_id)
    r.order_id,
    r.review_id,
    r.review_score,
    r.review_comment_title,
    r.review_comment_message,
    r.review_creation_date::timestamp    AS review_created_ts,
    r.review_answer_timestamp::timestamp AS review_answered_ts
FROM raw.order_reviews r
JOIN clean.orders o ON o.order_id = r.order_id
ORDER BY
    r.order_id,
    r.review_answer_timestamp::timestamp DESC,
    r.review_creation_date::timestamp DESC,
    r.review_id;

ALTER TABLE clean.order_reviews ADD PRIMARY KEY (order_id);

-- ---------------------------------------------------------------------
-- 5. products
--    - fautes d'orthographe d'origine corrigées (lenght -> length)
--    - traduction complétée pour les 2 catégories absentes de la table
--      de traduction ; catégorie manquante -> 'unknown'
--    - poids à 0 considéré comme manquant (NULL)
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.products CASCADE;
CREATE TABLE clean.products AS
SELECT
    p.product_id,
    p.product_category_name  AS category_pt,
    COALESCE(
        t.product_category_name_english,
        CASE p.product_category_name
            WHEN 'pc_gamer' THEN 'pc_gamer'
            WHEN 'portateis_cozinha_e_preparadores_de_alimentos'
                THEN 'portable_kitchen_food_processors'
        END,
        'unknown'
    )                                    AS category_en,
    p.product_name_lenght::int           AS name_length,
    p.product_description_lenght::int    AS description_length,
    p.product_photos_qty::int            AS photos_qty,
    NULLIF(p.product_weight_g, 0)        AS weight_g,
    p.product_length_cm                  AS length_cm,
    p.product_height_cm                  AS height_cm,
    p.product_width_cm                   AS width_cm
FROM raw.products p
LEFT JOIN raw.product_category_name_translation t
       ON t.product_category_name = p.product_category_name;

ALTER TABLE clean.products ADD PRIMARY KEY (product_id);

-- ---------------------------------------------------------------------
-- 6. customers : clients des commandes de la période
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.customers CASCADE;
CREATE TABLE clean.customers AS
SELECT
    c.customer_id,
    c.customer_unique_id,
    c.customer_zip_code_prefix  AS zip_prefix,
    c.customer_city             AS city,
    c.customer_state            AS state
FROM raw.customers c
JOIN clean.orders o ON o.customer_id = c.customer_id;

ALTER TABLE clean.customers ADD PRIMARY KEY (customer_id);

-- ---------------------------------------------------------------------
-- 7. sellers : tous les vendeurs
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.sellers CASCADE;
CREATE TABLE clean.sellers AS
SELECT
    seller_id,
    seller_zip_code_prefix  AS zip_prefix,
    seller_city             AS city,
    seller_state            AS state
FROM raw.sellers;

ALTER TABLE clean.sellers ADD PRIMARY KEY (seller_id);

-- ---------------------------------------------------------------------
-- 8. geolocation : une ligne par code postal
--    - points hors du Brésil écartés (rectangle approximatif)
--    - moyenne des coordonnées (absorbe aussi les doublons)
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.geolocation CASCADE;
CREATE TABLE clean.geolocation AS
SELECT
    geolocation_zip_code_prefix  AS zip_prefix,
    AVG(geolocation_lat)         AS lat,
    AVG(geolocation_lng)         AS lng,
    COUNT(*)                     AS nb_points
FROM raw.geolocation
WHERE geolocation_lat BETWEEN -34 AND 6
  AND geolocation_lng BETWEEN -74 AND -34
GROUP BY geolocation_zip_code_prefix;

ALTER TABLE clean.geolocation ADD PRIMARY KEY (zip_prefix);

-- =====================================================================
-- CONTRÔLES (à lancer après la création)
-- =====================================================================

-- Volumétrie : lignes = valeurs distinctes de la clé
SELECT 'orders' AS table_name, COUNT(*) AS nb_lignes, COUNT(DISTINCT order_id) AS nb_cles
FROM clean.orders                                   -- attendu : 99 092
UNION ALL SELECT 'order_items',    COUNT(*), COUNT(DISTINCT (order_id, order_item_id)) FROM clean.order_items
UNION ALL SELECT 'order_payments', COUNT(*), COUNT(DISTINCT (order_id, payment_sequential)) FROM clean.order_payments
UNION ALL SELECT 'order_reviews',  COUNT(*), COUNT(DISTINCT order_id) FROM clean.order_reviews
UNION ALL SELECT 'products',       COUNT(*), COUNT(DISTINCT product_id) FROM clean.products   -- attendu : 32 951
UNION ALL SELECT 'customers',      COUNT(*), COUNT(DISTINCT customer_id) FROM clean.customers
UNION ALL SELECT 'sellers',        COUNT(*), COUNT(DISTINCT seller_id) FROM clean.sellers     -- attendu : 3 095
UNION ALL SELECT 'geolocation',    COUNT(*), COUNT(DISTINCT zip_prefix) FROM clean.geolocation;

-- Commandes sans aucun article, par statut (775 avant filtre de période)
SELECT o.order_status, COUNT(*) AS nb_commandes
FROM clean.orders o
LEFT JOIN clean.order_items i ON i.order_id = o.order_id
WHERE i.order_id IS NULL
GROUP BY o.order_status
ORDER BY nb_commandes DESC;

-- Livraisons exploitables, et parmi elles celles dont la date transporteur
-- est exploitable pour décomposer le délai (H4)
SELECT
    COUNT(*) FILTER (WHERE has_valid_delivery)                            AS livraisons_valides,
    COUNT(*) FILTER (WHERE has_valid_delivery AND has_valid_carrier_date) AS avec_transporteur_valide
FROM clean.orders;

-- Remises au transporteur antérieures à l'achat
SELECT COUNT(*) AS transporteur_avant_achat
FROM clean.orders
WHERE carrier_ts < purchase_ts;

-- Catégories encore inconnues après nettoyage
SELECT category_en, COUNT(*) FROM clean.products
WHERE category_en = 'unknown' GROUP BY category_en;
