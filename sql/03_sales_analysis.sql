-- 1. Key sales metrics
-- GMV, AOV, orders, items sold and freight costs

SELECT
    COUNT(DISTINCT o.order_id) AS total_orders,
    COUNT(*) AS items_sold,
    ROUND(SUM(oi.price), 2) AS gmv,
    ROUND(
        SUM(oi.price) / COUNT(DISTINCT o.order_id),
        2
    ) AS aov,
    ROUND(AVG(oi.price), 2) AS avg_item_price,
    ROUND(SUM(oi.freight_value), 2) AS total_freight
FROM orders AS o
JOIN order_items AS oi
    ON o.order_id = oi.order_id
WHERE o.order_status = 'delivered';


-- 2. Monthly sales dynamics
-- Monthly orders, GMV and average order value

SELECT
    DATE_TRUNC('month', o.order_purchase_timestamp)::date
        AS month,
    COUNT(DISTINCT o.order_id) AS orders_count,
    ROUND(SUM(oi.price), 2) AS gmv,
    ROUND(
        SUM(oi.price) / COUNT(DISTINCT o.order_id),
        2
    ) AS aov
FROM orders AS o
JOIN order_items AS oi
    ON o.order_id = oi.order_id
WHERE o.order_status = 'delivered'
GROUP BY month
ORDER BY month;


-- 3. Product price statistics
-- Minimum, maximum and average item price

SELECT
    MIN(oi.price) AS min_price,
    MAX(oi.price) AS max_price,
    ROUND(AVG(oi.price), 2) AS avg_price
FROM order_items AS oi
JOIN orders AS o
    ON oi.order_id = o.order_id
WHERE o.order_status = 'delivered';


-- 4. Top 10 states by delivered orders

SELECT
    c.customer_state,
    COUNT(*) AS order_count
FROM orders AS o
JOIN customers AS c
    ON o.customer_id = c.customer_id
WHERE o.order_status = 'delivered'
GROUP BY c.customer_state
ORDER BY order_count DESC
LIMIT 10;


-- 5. Top 10 sellers by GMV

SELECT
    oi.seller_id,
    SUM(oi.price) AS gmv
FROM order_items AS oi
JOIN orders AS o
    ON oi.order_id = o.order_id
WHERE o.order_status = 'delivered'
GROUP BY oi.seller_id
ORDER BY gmv DESC
LIMIT 10;


-- 6. Sellers with more than 100 delivered orders

SELECT
    oi.seller_id,
    COUNT(DISTINCT o.order_id) AS orders_count
FROM order_items AS oi
JOIN orders AS o
    ON oi.order_id = o.order_id
WHERE o.order_status = 'delivered'
GROUP BY oi.seller_id
HAVING COUNT(DISTINCT o.order_id) > 100
ORDER BY orders_count DESC;


-- 7. Top 10 product categories by GMV

SELECT
    COALESCE(p.product_category_name, 'unknown') AS category,
    SUM(oi.price) AS gmv
FROM orders AS o
JOIN order_items AS oi
    ON o.order_id = oi.order_id
JOIN products AS p
    ON oi.product_id = p.product_id
WHERE o.order_status = 'delivered'
GROUP BY category
ORDER BY gmv DESC
LIMIT 10;