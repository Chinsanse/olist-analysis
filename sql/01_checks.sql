SELECT 'orders' AS t, COUNT(*) FROM raw.orders
UNION ALL SELECT 'order_items', COUNT(*) FROM raw.order_items
UNION ALL SELECT 'order_payments', COUNT(*) FROM raw.order_payments
UNION ALL SELECT 'order_reviews', COUNT(*) FROM raw.order_reviews
UNION ALL SELECT 'customers', COUNT(*) FROM raw.customers
UNION ALL SELECT 'products', COUNT(*) FROM raw.products
UNION ALL SELECT 'sellers', COUNT(*) FROM raw.sellers
UNION ALL SELECT 'geolocation', COUNT(*) FROM raw.geolocation;

-- Unicité des clés : les deux valeurs doivent être égales
SELECT COUNT(*) AS nb_lignes, COUNT(DISTINCT order_id) AS nb_commandes
FROM raw.orders;