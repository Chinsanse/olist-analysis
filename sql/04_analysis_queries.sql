-- =====================================================================
-- 04_analysis_queries.sql : requêtes d'analyse par question métier
-- Source principale : analytics.orders_enriched
-- Commandes "vendues" = is_sale et au moins un article (nb_items > 0)
-- Indicateurs de livraison = has_valid_delivery
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q1. Ventes : évolution mensuelle, avec variation mois par mois
-- ---------------------------------------------------------------------
WITH mensuel AS (
    SELECT
        purchase_month,
        COUNT(*)                AS nb_commandes,
        ROUND(SUM(revenue), 0)  AS ca,
        ROUND(AVG(revenue), 2)  AS panier_moyen
    FROM analytics.orders_enriched
    WHERE is_sale AND nb_items > 0
    GROUP BY purchase_month
)
SELECT
    purchase_month,
    nb_commandes,
    ca,
    panier_moyen,
    ROUND(100.0 * (ca - LAG(ca) OVER w) / NULLIF(LAG(ca) OVER w, 0), 1) AS var_ca_pct
FROM mensuel
WINDOW w AS (ORDER BY purchase_month)
ORDER BY purchase_month;

-- ---------------------------------------------------------------------
-- Q2a. Produits : top 10 des catégories par CA
-- ---------------------------------------------------------------------
SELECT
    p.category_en,
    COUNT(DISTINCT i.order_id)  AS nb_commandes,
    ROUND(SUM(i.price), 0)      AS ca,
    ROUND(100.0 * SUM(i.price) / SUM(SUM(i.price)) OVER (), 1) AS part_ca_pct
FROM clean.order_items i
JOIN clean.products p                ON p.product_id = i.product_id
JOIN analytics.orders_enriched o     ON o.order_id   = i.order_id
WHERE o.is_sale
GROUP BY p.category_en
ORDER BY ca DESC
LIMIT 10;

-- ---------------------------------------------------------------------
-- Q2b + Q3. Régions : CA, délai, retard et note par État du client
--    (CA = commandes livrées uniquement, États avec >= 100 commandes)
-- ---------------------------------------------------------------------
SELECT
    customer_state,
    COUNT(*)                                AS nb_commandes,
    ROUND(SUM(revenue), 0)                  AS ca_commandes_livrees,
    ROUND(AVG(delivery_days), 1)            AS delai_moyen_jours,
    ROUND(100.0 * AVG(is_late::int), 1)     AS taux_retard_pct,
    ROUND(AVG(review_score), 2)             AS note_moyenne
FROM analytics.orders_enriched
WHERE has_valid_delivery AND nb_items > 0
GROUP BY customer_state
HAVING COUNT(*) >= 100
ORDER BY ca_commandes_livrees DESC;

-- ---------------------------------------------------------------------
-- Q3. Logistique : taux de retard par mois (pics ?)
-- ---------------------------------------------------------------------
SELECT
    purchase_month,
    COUNT(*)                                AS livraisons,
    ROUND(AVG(delivery_days), 1)            AS delai_moyen_jours,
    ROUND(100.0 * AVG(is_late::int), 1)     AS taux_retard_pct
FROM analytics.orders_enriched
WHERE has_valid_delivery
GROUP BY purchase_month
ORDER BY purchase_month;

-- ---------------------------------------------------------------------
-- Q4 / H1. Satisfaction selon l'ampleur du retard
-- ---------------------------------------------------------------------
SELECT
    CASE
        WHEN NOT is_late     THEN '0 - à l''heure'
        WHEN days_late <= 3  THEN '1 - retard de 1 à 3 jours'
        WHEN days_late <= 7  THEN '2 - retard de 4 à 7 jours'
        ELSE                      '3 - retard de plus de 7 jours'
    END                                                       AS tranche_retard,
    COUNT(*)                                                  AS nb_commandes,
    ROUND(AVG(review_score), 2)                               AS note_moyenne,
    ROUND(100.0 * AVG((review_score <= 2)::int), 1)           AS pct_notes_basses
FROM analytics.orders_enriched
WHERE has_valid_delivery AND review_score IS NOT NULL
GROUP BY 1
ORDER BY 1;

-- Part des notes basses (<= 2) qui viennent de commandes en retard
-- (test du "principal facteur" de H1)
SELECT
    is_late,
    COUNT(*) FILTER (WHERE review_score <= 2)  AS notes_basses,
    ROUND(100.0 * COUNT(*) FILTER (WHERE review_score <= 2)
          / SUM(COUNT(*) FILTER (WHERE review_score <= 2)) OVER (), 1) AS part_des_notes_basses_pct
FROM analytics.orders_enriched
WHERE has_valid_delivery AND review_score IS NOT NULL
GROUP BY is_late
ORDER BY is_late;

-- ---------------------------------------------------------------------
-- H4. Où se perd le temps : vendeur ou transporteur ?
--    Comparaison des durées moyennes, commandes à l'heure vs en retard
-- ---------------------------------------------------------------------
SELECT
    is_late,
    COUNT(*)                          AS nb_commandes,
    ROUND(AVG(seller_days), 1)        AS jours_vendeur,
    ROUND(AVG(carrier_days), 1)       AS jours_transporteur,
    ROUND(AVG(delivery_days), 1)      AS jours_total
FROM analytics.orders_enriched
WHERE has_valid_delivery AND has_valid_carrier_date
GROUP BY is_late
ORDER BY is_late;

-- ---------------------------------------------------------------------
-- Q5. Fidélité : taux de réachat global
-- ---------------------------------------------------------------------
WITH clients AS (
    SELECT customer_unique_id, COUNT(*) AS nb_commandes
    FROM analytics.orders_enriched
    WHERE is_sale AND nb_items > 0
    GROUP BY customer_unique_id
)
SELECT
    COUNT(*)                                          AS nb_clients,
    COUNT(*) FILTER (WHERE nb_commandes >= 2)         AS clients_recurrents,
    ROUND(100.0 * COUNT(*) FILTER (WHERE nb_commandes >= 2) / COUNT(*), 2) AS taux_reachat_pct
FROM clients;

-- ---------------------------------------------------------------------
-- Q5 / H2. Réachat selon la note de la première commande
-- Limite : les clients acquis récemment ont eu moins de temps pour racheter
-- ---------------------------------------------------------------------
WITH premiere AS (
    SELECT DISTINCT ON (customer_unique_id)
        customer_unique_id, review_score
    FROM analytics.orders_enriched
    WHERE is_sale AND nb_items > 0
    ORDER BY customer_unique_id, purchase_ts
),
nb AS (
    SELECT customer_unique_id, COUNT(*) AS nb_commandes
    FROM analytics.orders_enriched
    WHERE is_sale AND nb_items > 0
    GROUP BY customer_unique_id
)
SELECT
    f.review_score                                         AS note_premiere_commande,
    COUNT(*)                                               AS nb_clients,
    ROUND(100.0 * AVG((n.nb_commandes >= 2)::int), 2)      AS taux_reachat_pct
FROM premiere f
JOIN nb n ON n.customer_unique_id = f.customer_unique_id
GROUP BY f.review_score
ORDER BY f.review_score;

-- ---------------------------------------------------------------------
-- Q5 / H3. Réachat selon le montant de la première commande (quartiles)
-- ---------------------------------------------------------------------
WITH premiere AS (
    SELECT DISTINCT ON (customer_unique_id)
        customer_unique_id, revenue
    FROM analytics.orders_enriched
    WHERE is_sale AND nb_items > 0
    ORDER BY customer_unique_id, purchase_ts
),
nb AS (
    SELECT customer_unique_id, COUNT(*) AS nb_commandes
    FROM analytics.orders_enriched
    WHERE is_sale AND nb_items > 0
    GROUP BY customer_unique_id
),
quartiles AS (
    SELECT f.customer_unique_id, f.revenue,
           NTILE(4) OVER (ORDER BY f.revenue) AS quartile
    FROM premiere f
)
SELECT
    q.quartile,
    ROUND(MIN(q.revenue), 2)                               AS montant_min,
    ROUND(MAX(q.revenue), 2)                               AS montant_max,
    COUNT(*)                                               AS nb_clients,
    ROUND(100.0 * AVG((n.nb_commandes >= 2)::int), 2)      AS taux_reachat_pct
FROM quartiles q
JOIN nb n ON n.customer_unique_id = q.customer_unique_id
GROUP BY q.quartile
ORDER BY q.quartile;

-- ---------------------------------------------------------------------
-- Q6. Vendeurs : les 20 pires taux de retard (>= 30 commandes livrées)
-- Une commande multi-vendeurs compte pour chacun de ses vendeurs
-- ---------------------------------------------------------------------
WITH vendeur_commande AS (
    SELECT DISTINCT seller_id, order_id
    FROM clean.order_items
)
SELECT
    s.seller_id,
    s.state                                AS etat_vendeur,
    COUNT(*)                               AS nb_commandes,
    ROUND(100.0 * AVG(o.is_late::int), 1)  AS taux_retard_pct,
    ROUND(AVG(o.seller_days), 1)           AS delai_vendeur_moyen,
    ROUND(AVG(o.review_score), 2)          AS note_moyenne
FROM vendeur_commande vc
JOIN analytics.orders_enriched o ON o.order_id  = vc.order_id
JOIN clean.sellers s             ON s.seller_id = vc.seller_id
WHERE o.has_valid_delivery
GROUP BY s.seller_id, s.state
HAVING COUNT(*) >= 30
ORDER BY taux_retard_pct DESC
LIMIT 20;
