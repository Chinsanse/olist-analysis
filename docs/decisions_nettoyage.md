# Décisions de nettoyage

Constats issus de l'audit (`notebooks/02_audit.ipynb`) et règles appliquées dans `sql/02_clean.sql`.
Les données brutes (`raw`) ne sont jamais modifiées : tout le nettoyage se fait dans le schéma `clean`.

## Période d'analyse

Janvier 2017 – août 2018, sur la date d'achat.
Les volumes mensuels confirment ce choix : 329 commandes en 2016 (sept. à déc.) et 20 en sept.-oct. 2018, soit 349 commandes exclues. Il reste **99 092 commandes** (sur 99 441).

## Constats et décisions

| Table | Constat | Volume | Décision |
|---|---|---|---|
| orders | Statuts : 96 478 `delivered`, 1 107 `shipped`, 625 `canceled`, 609 `unavailable`, 314 `invoiced`, 301 `processing`, 5 `created`, 2 `approved` | 99 441 | `is_sale` = statut hors `canceled`, `unavailable` et `created` (CA, nb de commandes, panier) |
| orders | Commandes `delivered` sans date de livraison client | 8 | Conservées, mais exclues des calculs de délai, retard et note (`has_valid_delivery`) |
| orders | Commandes `canceled` avec une date de livraison client | 6 | Même règle : seules les commandes `delivered` comptent pour la logistique |
| orders | Dates manquantes : validation du paiement, remise au transporteur, livraison client | 160 / 1 783 / 2 965 | Conservées en `NULL`, pas d'imputation |
| orders | Date estimée de livraison pas à minuit | 0 | Hypothèse confirmée : toutes les dates estimées sont à minuit, le retard est donc calculé au niveau du jour |
| orders | Validation du paiement avant achat / livraison avant achat | 0 / 0 | Aucune action |
| orders | Remise au transporteur avant validation du paiement | 1 359 (1,4 %) | Conservées : la date de validation n'entre dans aucun KPI. Cause non vérifiée (horodatages de systèmes différents ou paiement validé après l'expédition) |
| orders | Livraison client avant remise au transporteur | 23 | Écartées de la décomposition du délai vendeur / transporteur (`has_valid_carrier_date`), conservées pour le délai total |
| orders | Remise au transporteur antérieure à l'achat | 166 | Écartées de la décomposition du délai (`has_valid_carrier_date`), conservées pour le délai total |
| orders | Commandes sans article (775 avant filtre de période) | 739 sur la période : 602 `unavailable`, 132 `canceled`, 5 `created` | Ce sont des non-ventes : `created` est ajouté aux statuts exclus de `is_sale` |
| order_reviews | Commandes avec plusieurs avis | 547 | Un seul avis par commande, le plus récent |
| order_reviews | ... dont la note change entre les avis | 202 (37 %) | Confirme le choix de l'avis le plus récent (opinion finale du client) |
| order_reviews | `review_id` présent sur plusieurs commandes | 814 | Sans impact après dédoublonnage par commande |
| order_reviews | Commandes sans avis | 768 (0,8 %) | Conservées ; la note moyenne porte sur les commandes notées |
| order_reviews | Commentaire vide | 58,7 % | Conservé en `NULL` ; analyse de texte hors périmètre |
| order_items | Prix ≤ 0 | 0 | Aucune action |
| order_items | Frais de port à 0 | 383 | Conservés (livraison gratuite probable) |
| order_payments | `payment_type` = `not_defined` | 3 | Conservés, mentionnés dans le dictionnaire |
| order_payments | Montants ≤ 0 (6 `voucher`, 3 `not_defined`) | 9 | Conservés ; table non utilisée pour le CA |
| order_payments | Écart > 1 entre total payé et (prix + port) | 249 commandes (0,3 %) | Le CA est calculé à partir de `order_items`, pas des paiements |
| products | Catégorie, longueur du nom/description, nb de photos manquants | 610 (1,85 %) | Catégorie `unknown` |
| products | Poids et dimensions manquants | 2 | `NULL` |
| products | Poids = 0 | 4 | Traité comme manquant (`NULL`) |
| products | Catégories absentes de la table de traduction | 2 (`pc_gamer`, `portateis_cozinha_e_preparadores_de_alimentos`) | Traduction complétée manuellement dans `clean.products` |
| customers | 99 441 `customer_id` pour 96 096 `customer_unique_id` | | Identifier les clients par `customer_unique_id` |
| customers | Clients avec au moins 2 commandes (brut, tous statuts) | 3,1 % | À garder en tête pour H2 et H3 : peu de clients récurrents, conclusions prudentes |
| sellers | Aucune anomalie | | Aucune action |
| geolocation | Lignes entièrement dupliquées | 261 831 | Agrégation par code postal (moyenne lat/lng) |
| geolocation | Coordonnées hors Brésil | 42 | Écartées avant agrégation |
| geolocation | Clients / vendeurs sans géolocalisation | 0,28 % / 7 | Distance `NULL`, exclus de l'analyse de distance et du modèle |

## Autres modifications

- Colonnes `product_name_lenght` et `product_description_lenght` renommées en `name_length` et `description_length`.
- Colonnes de dates converties en `timestamp` (la date estimée de livraison en `date`).
- Montants convertis en `numeric(10, 2)`.
- Colonnes renommées de façon homogène : suffixe `_ts` pour les horodatages, préfixes de tables retirés.

## Contrôles après nettoyage

| Table | Lignes | Remarque |
|---|---|---|
| orders | 99 092 | Conforme au volume attendu |
| customers | 99 092 | Une ligne par commande de la période |
| order_items | 112 279 | 371 articles écartés (commandes hors période) |
| order_payments | 103 520 | |
| order_reviews | 98 330 | Une ligne par commande ; 762 commandes sans avis (0,8 %) |
| products | 32 951 | 610 en catégorie `unknown`, ce qui correspond aux 610 catégories manquantes : les 2 traductions manquantes ont bien été complétées |
| sellers | 3 095 | |
| geolocation | 19 010 | 19 015 codes postaux avant nettoyage : 5 ont disparu car tous leurs points étaient hors du Brésil |

- Dans chaque table, lignes = clés distinctes : aucun doublon.
- Livraisons valides : 96 203, dont 96 018 avec une date de remise au transporteur exploitable. La décomposition vendeur / transporteur (H4) est donc possible pour 99,8 % d'entre elles.
- Commandes avec au moins un article : 98 353.
