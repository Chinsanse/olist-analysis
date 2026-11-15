-- =====================================================================
-- 04b_followup_queries.sql : requêtes de suivi, issues des premiers résultats
-- =====================================================================

-- ---------------------------------------------------------------------
-- A. Délai promis vs délai réel par mois, et part de commandes non livrées
--    But : vérifier que l'amélioration apparente mi-2018 est réelle
--    (délai promis plus long ? commandes récentes pas encore livrées ?)
-- ---------------------------------------------------------------------
SELECT
    purchase_month,
    COUNT(*)                                                     AS commandes_vendues,
    ROUND(100.0 * AVG((NOT has_valid_delivery)::int), 1)         AS pct_non_livrees,
    ROUND(AVG(estimated_date - purchase_date)
          FILTER (WHERE has_valid_delivery), 1)                  AS delai_promis_moyen,
    ROUND(AVG(delivery_days), 1)                                 AS delai_reel_moyen
FROM analytics.orders_enriched
WHERE is_sale AND nb_items > 0
GROUP BY purchase_month
ORDER BY purchase_month;

-- ---------------------------------------------------------------------
-- B. H4 dans le temps : durée vendeur et transporteur par mois
--    But : comprendre les pics de retard de nov. 2017 et fév.-mars 2018
-- ---------------------------------------------------------------------
SELECT
    purchase_month,
    COUNT(*)                                AS livraisons,
    ROUND(AVG(seller_days), 1)              AS jours_vendeur,
    ROUND(AVG(carrier_days), 1)             AS jours_transporteur,
    ROUND(100.0 * AVG(is_late::int), 1)     AS taux_retard_pct
FROM analytics.orders_enriched
WHERE has_valid_delivery AND has_valid_carrier_date
GROUP BY purchase_month
ORDER BY purchase_month;

-- ---------------------------------------------------------------------
-- C. H4 avec les médianes (les moyennes sont sensibles aux valeurs extrêmes)
-- ---------------------------------------------------------------------
SELECT
    is_late,
    COUNT(*)                                                                          AS nb_commandes,
    ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY seller_days))::numeric, 1)     AS mediane_vendeur,
    ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY carrier_days))::numeric, 1)    AS mediane_transporteur,
    ROUND((PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY carrier_days))::numeric, 1)    AS p90_transporteur
FROM analytics.orders_enriched
WHERE has_valid_delivery AND has_valid_carrier_date
GROUP BY is_late
ORDER BY is_late;

-- ---------------------------------------------------------------------
-- D. H4, côté vendeur : le vendeur a-t-il dépassé sa date limite d'expédition ?
--    On compare la remise au transporteur à la date limite la plus tardive
--    de la commande (au niveau du jour) : un dépassement est donc certain.
-- ---------------------------------------------------------------------
WITH limite AS (
    SELECT order_id, MAX(shipping_limit_ts) AS shipping_limit_ts
    FROM clean.order_items
    GROUP BY order_id
)
SELECT
    (c.carrier_ts::date > l.shipping_limit_ts::date)  AS vendeur_hors_delai,
    COUNT(*)                                          AS nb_commandes,
    ROUND(100.0 * AVG(o.is_late::int), 1)             AS taux_retard_pct
FROM analytics.orders_enriched o
JOIN clean.orders c ON c.order_id = o.order_id
JOIN limite l       ON l.order_id = o.order_id
WHERE o.has_valid_delivery AND o.has_valid_carrier_date
GROUP BY 1
ORDER BY 1;

-- ---------------------------------------------------------------------
-- E. H1 : que se passe-t-il pour les notes basses des commandes À L'HEURE ?
--    (deux tiers des notes basses ne viennent pas d'un retard)
-- ---------------------------------------------------------------------
-- E1. Catégories (>= 500 commandes à l'heure notées)
WITH commande_categorie AS (
    SELECT DISTINCT i.order_id, p.category_en
    FROM clean.order_items i
    JOIN clean.products p ON p.product_id = i.product_id
)
SELECT
    cc.category_en,
    COUNT(*)                                              AS nb_commandes,
    ROUND(100.0 * AVG((o.review_score <= 2)::int), 1)     AS pct_notes_basses
FROM analytics.orders_enriched o
JOIN commande_categorie cc ON cc.order_id = o.order_id
WHERE o.has_valid_delivery AND NOT o.is_late AND o.review_score IS NOT NULL
GROUP BY cc.category_en
HAVING COUNT(*) >= 500
ORDER BY pct_notes_basses DESC
LIMIT 10;

-- E2. Commandes multi-articles / multi-vendeurs
SELECT
    (nb_items > 1)                                        AS multi_articles,
    (nb_sellers > 1)                                      AS multi_vendeurs,
    COUNT(*)                                              AS nb_commandes,
    ROUND(100.0 * AVG((review_score <= 2)::int), 1)       AS pct_notes_basses
FROM analytics.orders_enriched
WHERE has_valid_delivery AND NOT is_late AND review_score IS NOT NULL
GROUP BY 1, 2
ORDER BY 1, 2;

-- ---------------------------------------------------------------------
-- F. Q6 : vendeurs classés par retards EN EXCÈS (au-delà du taux moyen)
--    Plus robuste que le taux brut, qui est instable sur de petits volumes
-- ---------------------------------------------------------------------
WITH vendeur_commande AS (
    SELECT DISTINCT seller_id, order_id
    FROM clean.order_items
),
global AS (
    SELECT AVG(is_late::int) AS taux
    FROM analytics.orders_enriched
    WHERE has_valid_delivery
)
SELECT
    s.seller_id,
    s.state                                              AS etat_vendeur,
    COUNT(*)                                             AS nb_commandes,
    SUM(o.is_late::int)                                  AS nb_retards,
    ROUND(SUM(o.is_late::int) - COUNT(*) * (SELECT taux FROM global), 1) AS retards_en_exces,
    ROUND(AVG(o.seller_days), 1)                         AS delai_vendeur_moyen
FROM vendeur_commande vc
JOIN analytics.orders_enriched o ON o.order_id  = vc.order_id
JOIN clean.sellers s             ON s.seller_id = vc.seller_id
WHERE o.has_valid_delivery
GROUP BY s.seller_id, s.state
ORDER BY retards_en_exces DESC
LIMIT 20;

-- ---------------------------------------------------------------------
-- G. Pic de novembre 2017 : ventes quotidiennes (Black Friday ou Noël ?)
--    Le Black Friday 2017 tombait le vendredi 24 novembre
-- ---------------------------------------------------------------------
SELECT
    purchase_date,
    COUNT(*)                AS nb_commandes,
    ROUND(SUM(revenue), 0)  AS ca
FROM analytics.orders_enriched
WHERE is_sale AND nb_items > 0
  AND purchase_date BETWEEN DATE '2017-11-01' AND DATE '2017-12-31'
GROUP BY purchase_date
ORDER BY purchase_date;

-- ---------------------------------------------------------------------
-- H. Cohorte Black Friday : retard et délai selon le jour d'achat
--    But : vérifier si les commandes du Black Friday expliquent les retards
--    de fin 2017
-- ---------------------------------------------------------------------
SELECT
    purchase_date,
    COUNT(*)                                AS livraisons,
    ROUND(100.0 * AVG(is_late::int), 1)     AS taux_retard_pct,
    ROUND(AVG(delivery_days), 1)            AS delai_moyen_jours
FROM analytics.orders_enriched
WHERE has_valid_delivery
  AND purchase_date BETWEEN DATE '2017-11-15' AND DATE '2017-12-05'
GROUP BY purchase_date
ORDER BY purchase_date;
