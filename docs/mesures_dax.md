# Mesures DAX

Les mesures sont rangées dans une table vide `Mesures` (Accueil → Entrer des données → table vide, nommée `Mesures`).
Chaque mesure se crée avec Modélisation → Nouvelle mesure.

## Mesures de base

```dax
CA =
CALCULATE (
    SUM ( fact_order_items[price] ),
    fact_order_items[is_sale] = TRUE ()
)
```
Somme des prix des articles des commandes vendues. Frais de port exclus.

```dax
Nb commandes =
CALCULATE (
    COUNTROWS ( fact_orders ),
    fact_orders[is_sale] = TRUE (),
    fact_orders[nb_items] > 0
)
```
Commandes vendues (hors annulées, indisponibles et créées) ayant au moins un article.

```dax
Panier moyen =
DIVIDE ( [CA], [Nb commandes] )
```

```dax
Livraisons valides =
CALCULATE (
    COUNTROWS ( fact_orders ),
    fact_orders[has_valid_delivery] = TRUE ()
)
```

```dax
Commandes en retard =
CALCULATE (
    COUNTROWS ( fact_orders ),
    fact_orders[is_late] = TRUE ()
)
```

```dax
Taux de retard =
DIVIDE ( [Commandes en retard], [Livraisons valides] )
```
Livraison après la date estimée, comparée au niveau du jour (calculé dans le SQL).

```dax
Délai moyen (jours) =
AVERAGE ( fact_orders[delivery_days] )
```
`delivery_days` est vide pour les commandes sans livraison valide : elles sont ignorées par `AVERAGE`.

```dax
Note moyenne =
CALCULATE (
    AVERAGE ( fact_orders[review_score] ),
    fact_orders[has_valid_delivery] = TRUE ()
)
```
Note des commandes avec livraison valide, un seul avis par commande (le plus récent).

## Formats conseillés

| Mesure | Format |
|---|---|
| CA, Panier moyen | Nombre décimal, 0 à 2 décimales, séparateur de milliers |
| Taux de retard | Pourcentage, 1 décimale |
| Délai moyen (jours) | Nombre décimal, 1 décimale |
| Note moyenne | Nombre décimal, 2 décimales |

## Réconciliation avec le SQL

Affiche chaque mesure dans une carte (sans filtre), puis dans un tableau par `dim_date[year_month]`. Les valeurs doivent correspondre à celles des requêtes SQL.

| Mesure | Total attendu | Novembre 2017 attendu |
|---|---|---|
| CA | environ 13 449 529 | 1 003 862 |
| Nb commandes | 97 905 | 7 421 |
| Panier moyen | environ 137,4 | 135,27 |
| Livraisons valides | 96 203 | à noter |
| Taux de retard | 6,8 % | 12,4 % |
| Délai moyen (jours) | 12,5 | 15,1 |
| Note moyenne | 4,16 | à noter |

Les totaux de CA et de commandes sont la somme des valeurs mensuelles de la requête Q1 (CA arrondi à l'unité : écart possible de quelques unités).
Un écart plus important signale un problème de relation ou de filtre dans le modèle : à corriger avant de continuer.
