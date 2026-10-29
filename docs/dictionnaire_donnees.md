# Dictionnaire de données

**Source** : Brazilian E-Commerce Public Dataset by Olist (Kaggle)
**Schéma PostgreSQL** : `raw` (données brutes importées sans modification)
**Période d'analyse retenue** : janvier 2017 – août 2018

> Les types ci-dessous sont ceux obtenus après l'import pandas. Les colonnes de dates sont en `text` et seront converties en `timestamp` lors du nettoyage.

## Relations entre les tables

```
customers (1) ────< orders (1) ────< order_items >──── (1) products >──── (1) product_category_name_translation
                       │                  │
                       │                  └────── (1) sellers
                       ├────< order_payments
                       └────< order_reviews

customers.customer_zip_code_prefix ┐
sellers.seller_zip_code_prefix     ┴──> geolocation.geolocation_zip_code_prefix (non unique)
```

## Points d'attention (pièges identifiés)

| Sujet | Détail |
|---|---|
| Identifiant client | `customer_id` change à **chaque commande**. Pour identifier un client réel, utiliser `customer_unique_id`. |
| Avis multiples | Quelques commandes ont plusieurs avis. Règle retenue : garder l'avis le plus récent par commande. |
| Date estimée de livraison | Comparer au niveau du **jour** pour calculer les retards. |
| Géolocalisation | Plusieurs lignes par code postal : agréger (moyenne lat/lng) avant toute jointure. |
| Noms de colonnes | `product_name_lenght` et `product_description_lenght` contiennent une faute d'orthographe d'origine (« lenght »), conservée telle quelle. |
| Valeurs manquantes | Dates de livraison nulles pour les commandes non livrées ; attributs produits manquants pour certaines références. |

---

## customers

Une ligne par couple (client, commande).
**Clé primaire** : `customer_id`
**Clés étrangères** : `customer_zip_code_prefix` → `geolocation.geolocation_zip_code_prefix` (non unique)

| Colonne | Type | Description |
|---|---|---|
| customer_id | text | Identifiant du client **propre à une commande** (lien avec `orders`) |
| customer_unique_id | text | Identifiant unique du client réel, permet de repérer les réachats |
| customer_zip_code_prefix | bigint | 5 premiers chiffres du code postal du client |
| customer_city | text | Ville du client |
| customer_state | text | État brésilien du client (code à 2 lettres) |

---

## geolocation

Coordonnées géographiques associées aux codes postaux brésiliens.
**Clé primaire** : aucune (plusieurs lignes par code postal)

| Colonne | Type | Description |
|---|---|---|
| geolocation_zip_code_prefix | bigint | 5 premiers chiffres du code postal |
| geolocation_lat | double precision | Latitude |
| geolocation_lng | double precision | Longitude |
| geolocation_city | text | Ville |
| geolocation_state | text | État (code à 2 lettres) |

---

## orders

Une ligne par commande, table centrale du modèle.
**Clé primaire** : `order_id`
**Clés étrangères** : `customer_id` → `customers.customer_id`

| Colonne | Type | Type cible | Description |
|---|---|---|---|
| order_id | text | text | Identifiant unique de la commande |
| customer_id | text | text | Identifiant du client pour cette commande |
| order_status | text | text | Statut de la commande (`shipped`, `unavailable`, `invoiced`, `created`, `approved`, `processing`, `delivered`, `canceled`) |
| order_purchase_timestamp | text | timestamp | Date et heure de l'achat |
| order_approved_at | text | timestamp | Date et heure de validation du paiement |
| order_delivered_carrier_date | text | timestamp | Date de remise de la commande au transporteur par le vendeur |
| order_delivered_customer_date | text | timestamp | Date de livraison effective au client |
| order_estimated_delivery_date | text | date | Date de livraison estimée communiquée au client fixé à minuit |

---

## order_items

Une ligne par article dans une commande.
**Clé primaire** : (`order_id`, `order_item_id`)
**Clés étrangères** : `order_id` → `orders`, `product_id` → `products`, `seller_id` → `sellers`

| Colonne | Type | Type cible | Description |
|---|---|---|---|
| order_id | text | text | Identifiant de la commande |
| order_item_id | bigint | bigint | Numéro séquentiel de l'article au sein de la commande |
| product_id | text | text | Identifiant du produit |
| seller_id | text | text | Identifiant du vendeur |
| shipping_limit_date | text | timestamp | Date limite de remise de l'article au transporteur par le vendeur |
| price | double precision | numeric | Prix de l'article (hors frais de port) |
| freight_value | double precision | numeric | Frais de port de l'article |

---

## order_payments

Une ligne par paiement (une commande peut être réglée en plusieurs paiements).
**Clé primaire** : (`order_id`, `payment_sequential`)
**Clés étrangères** : `order_id` → `orders`

| Colonne | Type | Description |
|---|---|---|
| order_id | text | Identifiant de la commande |
| payment_sequential | bigint | Numéro d'ordre du paiement au sein de la commande |
| payment_type | text | Moyen de paiement (carte de crédit, boleto, voucher, carte de débit) |
| payment_installments | bigint | Nombre de versements choisi par le client |
| payment_value | double precision | Montant du paiement |

---

## order_reviews

Avis laissés par les clients après livraison.
**Clé primaire** : (`review_id`, `order_id`), car un même `review_id` peut apparaître sur plusieurs commandes
**Clés étrangères** : `order_id` → `orders`

| Colonne | Type | Type cible | Description |
|---|---|---|---|
| review_id | text | text | Identifiant de l'avis |
| order_id | text | text | Identifiant de la commande concernée |
| review_score | bigint | bigint | Note de satisfaction, de 1 (très insatisfait) à 5 (très satisfait) |
| review_comment_title | text | text | Titre du commentaire (souvent vide) |
| review_comment_message | text | text | Texte du commentaire (souvent vide) |
| review_creation_date | text | timestamp | Date d'envoi de l'enquête de satisfaction au client |
| review_answer_timestamp | text | timestamp | Date et heure de réponse du client |

---

## products

Une ligne par produit.
**Clé primaire** : `product_id`
**Clés étrangères** : `product_category_name` → `product_category_name_translation`

| Colonne | Type | Description |
|---|---|---|
| product_id | text | Identifiant unique du produit |
| product_category_name | text | Catégorie du produit (en portugais) |
| product_name_lenght | double precision | Nombre de caractères du nom du produit |
| product_description_lenght | double precision | Nombre de caractères de la description |
| product_photos_qty | double precision | Nombre de photos publiées |
| product_weight_g | double precision | Poids du produit en grammes |
| product_length_cm | double precision | Longueur du produit en cm |
| product_height_cm | double precision | Hauteur du produit en cm |
| product_width_cm | double precision | Largeur du produit en cm |

---

## product_category_name_translation

Table de correspondance des catégories portugais → anglais.
**Clé primaire** : `product_category_name`

| Colonne | Type | Description |
|---|---|---|
| product_category_name | text | Nom de la catégorie en portugais |
| product_category_name_english | text | Nom de la catégorie en anglais |

---

## sellers

Une ligne par vendeur.
**Clé primaire** : `seller_id`
**Clés étrangères** : `seller_zip_code_prefix` → `geolocation.geolocation_zip_code_prefix` (non unique)

| Colonne | Type | Description |
|---|---|---|
| seller_id | text | Identifiant unique du vendeur |
| seller_zip_code_prefix | bigint | 5 premiers chiffres du code postal du vendeur |
| seller_city | text | Ville du vendeur |
| seller_state | text | État brésilien du vendeur (code à 2 lettres) |