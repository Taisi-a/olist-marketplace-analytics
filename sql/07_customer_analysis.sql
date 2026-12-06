
-- 1. Customer overview and repeat purchase rate

WITH customer_orders AS (
    SELECT
        c.customer_unique_id,
        COUNT(*) AS orders_count
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
    GROUP BY c.customer_unique_id
)
SELECT
    COUNT(*) AS unique_customers,
    COUNT(*) FILTER (
        WHERE orders_count = 1
    ) AS one_time_customers,
    COUNT(*) FILTER (
        WHERE orders_count > 1
    ) AS repeat_customers,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE orders_count > 1)
        / COUNT(*), 2
    ) AS repeat_purchase_pct,
    ROUND(AVG(orders_count), 3) AS orders_per_customer
FROM customer_orders;


-- 2. Purchase frequency distribution

WITH customer_orders AS (
    SELECT
        c.customer_unique_id,
        COUNT(*) AS orders_count
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
    GROUP BY c.customer_unique_id
)
SELECT
    orders_count,
    COUNT(*) AS customers_count,
    ROUND(
        100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2
    ) AS share_pct
FROM customer_orders
GROUP BY orders_count
ORDER BY orders_count;


-- 3. New and returning customers by month

WITH customer_activity AS (
    SELECT DISTINCT
        c.customer_unique_id,
        DATE_TRUNC(
            'month', o.order_purchase_timestamp
        )::date AS month
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
),
first_purchase AS (
    SELECT
        customer_unique_id,
        MIN(month) AS first_month
    FROM customer_activity
    GROUP BY customer_unique_id
)
SELECT
    ca.month,
    COUNT(*) AS active_customers,
    COUNT(*) FILTER (
        WHERE ca.month = fp.first_month
    ) AS new_customers,
    COUNT(*) FILTER (
        WHERE ca.month > fp.first_month
    ) AS returning_customers,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE ca.month > fp.first_month
        ) / COUNT(*), 2
    ) AS returning_share_pct
FROM customer_activity ca
JOIN first_purchase fp
    ON ca.customer_unique_id = fp.customer_unique_id
GROUP BY ca.month
ORDER BY ca.month;


-- 4. Time between repeat purchases

WITH purchase_history AS (
    SELECT
        c.customer_unique_id,
        o.order_purchase_timestamp,
        LAG(o.order_purchase_timestamp) OVER (
            PARTITION BY c.customer_unique_id
            ORDER BY o.order_purchase_timestamp, o.order_id
        ) AS previous_purchase
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
),
purchase_intervals AS (
    SELECT
        EXTRACT(EPOCH FROM (
            order_purchase_timestamp - previous_purchase
        )) / 86400.0 AS days_between
    FROM purchase_history
    WHERE previous_purchase IS NOT NULL
)
SELECT
    COUNT(*) AS repeat_purchase_intervals,
    ROUND(AVG(days_between), 2) AS avg_days_between,
    ROUND(
        PERCENTILE_CONT(0.5)
        WITHIN GROUP (ORDER BY days_between)::numeric, 2
    ) AS median_days_between
FROM purchase_intervals;


-- 5. One-time vs repeat customer value

WITH customer_value AS (
    SELECT
        c.customer_unique_id,
        COUNT(DISTINCT o.order_id) AS frequency,
        SUM(oi.price) AS monetary
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY c.customer_unique_id
)
SELECT
    CASE
        WHEN frequency = 1 THEN 'One-time'
        ELSE 'Repeat'
    END AS customer_type,
    COUNT(*) AS customers_count,
    ROUND(SUM(monetary), 2) AS total_gmv,
    ROUND(AVG(monetary), 2) AS avg_customer_value,
    ROUND(AVG(frequency), 2) AS avg_frequency,
    ROUND(
        SUM(monetary) / SUM(frequency), 2
    ) AS aov
FROM customer_value
GROUP BY 1;


-- 6. Payment methods
-- Payment records, not unique orders.

SELECT
    p.payment_type,
    COUNT(*) AS payment_records,
    COUNT(DISTINCT p.order_id) AS orders_count,
    ROUND(SUM(p.payment_value), 2) AS total_payment,
    ROUND(
        100.0 * SUM(p.payment_value)
        / SUM(SUM(p.payment_value)) OVER (), 2
    ) AS payment_value_share_pct
FROM payments p
JOIN orders o ON p.order_id = o.order_id
WHERE o.order_status = 'delivered'
GROUP BY p.payment_type
ORDER BY total_payment DESC;


-- 7. Credit card installments

SELECT
    p.payment_installments,
    COUNT(*) AS payment_records,
    ROUND(AVG(p.payment_value), 2) AS avg_payment_value,
    ROUND(SUM(p.payment_value), 2) AS total_payment_value
FROM payments p
JOIN orders o ON p.order_id = o.order_id
WHERE o.order_status = 'delivered'
  AND p.payment_type = 'credit_card'
GROUP BY p.payment_installments
ORDER BY p.payment_installments;


-- 8. RFM customer segmentation
-- Reference date: day after the last delivered-order purchase.
-- Fixed thresholds are exploratory business rules.

WITH reference_date AS (
    SELECT
        MAX(order_purchase_timestamp)::date + 1 AS snapshot_date
    FROM orders
    WHERE order_status = 'delivered'
),
rfm AS (
    SELECT
        c.customer_unique_id,
        rd.snapshot_date
            - MAX(o.order_purchase_timestamp)::date AS recency,
        COUNT(DISTINCT o.order_id) AS frequency,
        SUM(oi.price) AS monetary
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    JOIN order_items oi ON o.order_id = oi.order_id
    CROSS JOIN reference_date rd
    WHERE o.order_status = 'delivered'
    GROUP BY c.customer_unique_id, rd.snapshot_date
),
thresholds AS (
    SELECT
        PERCENTILE_CONT(0.8)
        WITHIN GROUP (ORDER BY monetary) AS high_value_threshold
    FROM rfm
),
segments AS (
    SELECT
        rfm.*,
        CASE
            WHEN recency <= 90
                 AND frequency >= 2
                 AND monetary >= high_value_threshold
                THEN 'Champions'
            WHEN recency <= 180 AND frequency >= 2
                THEN 'Active repeat'
            WHEN recency > 180 AND frequency >= 2
                THEN 'At risk repeat'
            WHEN recency <= 90 AND frequency = 1
                THEN 'Recent one-time'
            WHEN recency <= 180 AND frequency = 1
                THEN 'One-time potential'
            ELSE 'Inactive one-time'
        END AS segment
    FROM rfm
    CROSS JOIN thresholds
)
SELECT
    segment,
    COUNT(*) AS customers_count,
    ROUND(
        100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2
    ) AS customers_share_pct,
    ROUND(AVG(recency), 2) AS avg_recency,
    ROUND(AVG(frequency), 2) AS avg_frequency,
    ROUND(AVG(monetary), 2) AS avg_customer_value,
    ROUND(SUM(monetary), 2) AS total_gmv
FROM segments
GROUP BY segment
ORDER BY total_gmv DESC;
