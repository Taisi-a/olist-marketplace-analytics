
-- 1. Table row counts

SELECT 'customers' AS table_name, COUNT(*) AS row_count
FROM customers
UNION ALL
SELECT 'orders', COUNT(*) FROM orders
UNION ALL
SELECT 'order_items', COUNT(*) FROM order_items
UNION ALL
SELECT 'products', COUNT(*) FROM products
UNION ALL
SELECT 'sellers', COUNT(*) FROM sellers
UNION ALL
SELECT 'payments', COUNT(*) FROM payments
UNION ALL
SELECT 'reviews', COUNT(*) FROM reviews
UNION ALL
SELECT 'geolocation', COUNT(*) FROM geolocation
UNION ALL
SELECT 'category_translation', COUNT(*) FROM category_translation;


-- 2. Duplicate identifiers

SELECT
    'orders.order_id' AS check_name,
    COUNT(*) - COUNT(DISTINCT order_id) AS duplicate_count
FROM orders
UNION ALL
SELECT
    'customers.customer_id',
    COUNT(*) - COUNT(DISTINCT customer_id)
FROM customers
UNION ALL
SELECT
    'order_items composite key',
    COUNT(*) - COUNT(DISTINCT (order_id, order_item_id))
FROM order_items
UNION ALL
SELECT
    'payments composite key',
    COUNT(*) - COUNT(DISTINCT (order_id, payment_sequential))
FROM payments
UNION ALL
SELECT
    'reviews composite key',
    COUNT(*) - COUNT(DISTINCT (review_id, order_id))
FROM reviews;


-- 3. Missing values

SELECT
    'Delivered orders without delivery date' AS check_name,
    COUNT(*) AS affected_rows
FROM orders
WHERE order_status = 'delivered'
  AND order_delivered_customer_date IS NULL

UNION ALL

SELECT 'Products without category', COUNT(*)
FROM products
WHERE product_category_name IS NULL

UNION ALL

SELECT 'Products without physical dimensions', COUNT(*)
FROM products
WHERE product_weight_g IS NULL
   OR product_length_cm IS NULL
   OR product_height_cm IS NULL
   OR product_width_cm IS NULL

UNION ALL

SELECT 'Reviews without comment', COUNT(*)
FROM reviews
WHERE review_comment_message IS NULL
   OR TRIM(review_comment_message) = '';


-- 4. Missing related records

SELECT
    'Delivered orders without items' AS check_name,
    COUNT(*) AS affected_orders
FROM orders o
WHERE o.order_status = 'delivered'
  AND NOT EXISTS (
      SELECT 1 FROM order_items oi
      WHERE oi.order_id = o.order_id
  )

UNION ALL

SELECT 'Orders without payments', COUNT(*)
FROM orders o
WHERE NOT EXISTS (
    SELECT 1 FROM payments p
    WHERE p.order_id = o.order_id
)

UNION ALL

SELECT 'Orders without reviews', COUNT(*)
FROM orders o
WHERE NOT EXISTS (
    SELECT 1 FROM reviews r
    WHERE r.order_id = o.order_id
);


-- 5. Invalid values and timestamps

SELECT
    'Negative item price' AS check_name,
    COUNT(*) AS affected_rows
FROM order_items
WHERE price < 0

UNION ALL

SELECT 'Negative freight value', COUNT(*)
FROM order_items
WHERE freight_value < 0

UNION ALL

SELECT 'Invalid review score', COUNT(*)
FROM reviews
WHERE review_score NOT BETWEEN 1 AND 5
   OR review_score IS NULL

UNION ALL

SELECT 'Approval before purchase', COUNT(*)
FROM orders
WHERE order_approved_at < order_purchase_timestamp

UNION ALL

SELECT 'Carrier handover before approval', COUNT(*)
FROM orders
WHERE order_delivered_carrier_date < order_approved_at

UNION ALL

SELECT 'Delivery before carrier handover', COUNT(*)
FROM orders
WHERE order_delivered_customer_date
    < order_delivered_carrier_date

UNION ALL

SELECT 'Delivery before purchase', COUNT(*)
FROM orders
WHERE order_delivered_customer_date
    < order_purchase_timestamp;


-- 6. Multiple reviews per order

WITH review_counts AS (
    SELECT
        order_id,
        COUNT(*) AS review_count
    FROM reviews
    GROUP BY order_id
)
SELECT
    COUNT(*) AS reviewed_orders,
    COUNT(*) FILTER (
        WHERE review_count > 1
    ) AS orders_with_multiple_reviews,
    MAX(review_count) AS max_reviews_per_order
FROM review_counts;


-- 7. Categories without English translation

SELECT
    p.product_category_name,
    COUNT(*) AS products_count
FROM products p
LEFT JOIN category_translation ct
    ON p.product_category_name = ct.product_category_name
WHERE p.product_category_name IS NOT NULL
  AND ct.product_category_name IS NULL
GROUP BY p.product_category_name;


-- 8. Payment reconciliation

WITH item_totals AS (
    SELECT
        order_id,
        SUM(price + freight_value) AS expected_payment
    FROM order_items
    GROUP BY order_id
),
payment_totals AS (
    SELECT
        order_id,
        SUM(payment_value) AS actual_payment
    FROM payments
    GROUP BY order_id
),
comparison AS (
    SELECT
        it.order_id,
        it.expected_payment,
        pt.actual_payment,
        pt.actual_payment - it.expected_payment AS difference
    FROM item_totals it
    JOIN payment_totals pt ON it.order_id = pt.order_id
    JOIN orders o ON it.order_id = o.order_id
    WHERE o.order_status = 'delivered'
)
SELECT
    COUNT(*) AS compared_orders,
    COUNT(*) FILTER (
        WHERE ABS(difference) > 0.01
    ) AS mismatched_orders,
    ROUND(AVG(ABS(difference)), 2) AS avg_absolute_difference,
    ROUND(MAX(ABS(difference)), 2) AS max_absolute_difference
FROM comparison;


-- 9. Geolocation duplicates

SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT geolocation_zip_code_prefix)
        AS unique_zip_prefixes,
    COUNT(*) - COUNT(DISTINCT (
        geolocation_zip_code_prefix,
        geolocation_lat,
        geolocation_lng,
        geolocation_city,
        geolocation_state
    )) AS exact_duplicate_rows
FROM geolocation;
