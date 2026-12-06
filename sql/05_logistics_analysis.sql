
-- 1. Overall delivery performance

WITH delivery AS (
    SELECT
        order_id,
        EXTRACT(EPOCH FROM (
            order_delivered_customer_date
            - order_purchase_timestamp
        )) / 86400.0 AS delivery_days,
        order_delivered_customer_date::date
            - order_estimated_delivery_date::date AS delay_days
    FROM orders
    WHERE order_status = 'delivered'
      AND order_delivered_customer_date IS NOT NULL
      AND order_estimated_delivery_date IS NOT NULL
      AND order_delivered_customer_date >= order_purchase_timestamp
)
SELECT
    COUNT(*) AS analyzed_orders,
    ROUND(AVG(delivery_days), 2) AS avg_delivery_days,
    ROUND(
        PERCENTILE_CONT(0.5)
        WITHIN GROUP (ORDER BY delivery_days)::numeric, 2
    ) AS median_delivery_days,
    ROUND(
        PERCENTILE_CONT(0.9)
        WITHIN GROUP (ORDER BY delivery_days)::numeric, 2
    ) AS p90_delivery_days,
    COUNT(*) FILTER (
        WHERE delay_days > 0
    ) AS late_orders,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE delay_days <= 0)
        / COUNT(*), 2
    ) AS on_time_delivery_pct,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE delay_days > 0)
        / COUNT(*), 2
    ) AS late_delivery_pct,
    ROUND(
        AVG(delay_days) FILTER (WHERE delay_days > 0), 2
    ) AS avg_delay_days
FROM delivery;


-- 2. Order fulfillment stages

SELECT
    ROUND(AVG(
        EXTRACT(EPOCH FROM (
            order_approved_at - order_purchase_timestamp
        )) / 86400.0
    ) FILTER (
        WHERE order_approved_at >= order_purchase_timestamp
    ), 2) AS avg_approval_days,

    ROUND(AVG(
        EXTRACT(EPOCH FROM (
            order_delivered_carrier_date - order_approved_at
        )) / 86400.0
    ) FILTER (
        WHERE order_delivered_carrier_date >= order_approved_at
    ), 2) AS avg_processing_days,

    ROUND(AVG(
        EXTRACT(EPOCH FROM (
            order_delivered_customer_date
            - order_delivered_carrier_date
        )) / 86400.0
    ) FILTER (
        WHERE order_delivered_customer_date
            >= order_delivered_carrier_date
    ), 2) AS avg_transit_days
FROM orders
WHERE order_status = 'delivered';


-- 3. Monthly delivery performance

SELECT
    DATE_TRUNC('month', order_purchase_timestamp)::date AS month,
    COUNT(*) AS orders_count,
    ROUND(AVG(
        EXTRACT(EPOCH FROM (
            order_delivered_customer_date
            - order_purchase_timestamp
        )) / 86400.0
    ), 2) AS avg_delivery_days,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE order_delivered_customer_date::date
                > order_estimated_delivery_date::date
        ) / COUNT(*), 2
    ) AS late_delivery_pct
FROM orders
WHERE order_status = 'delivered'
  AND order_delivered_customer_date IS NOT NULL
  AND order_estimated_delivery_date IS NOT NULL
  AND order_delivered_customer_date >= order_purchase_timestamp
  AND order_purchase_timestamp >= '2017-01-01'
  AND order_purchase_timestamp < '2018-09-01'
GROUP BY 1
ORDER BY month;


-- 4. Delivery performance by customer state

SELECT
    c.customer_state,
    COUNT(*) AS orders_count,
    ROUND(AVG(
        EXTRACT(EPOCH FROM (
            o.order_delivered_customer_date
            - o.order_purchase_timestamp
        )) / 86400.0
    ), 2) AS avg_delivery_days,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE o.order_delivered_customer_date::date
                > o.order_estimated_delivery_date::date
        ) / COUNT(*), 2
    ) AS late_delivery_pct
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.order_estimated_delivery_date IS NOT NULL
  AND o.order_delivered_customer_date >= o.order_purchase_timestamp
GROUP BY c.customer_state
ORDER BY late_delivery_pct DESC;


-- 5. Delivery delay distribution

WITH delivery AS (
    SELECT
        order_delivered_customer_date::date
            - order_estimated_delivery_date::date AS delay_days
    FROM orders
    WHERE order_status = 'delivered'
      AND order_delivered_customer_date IS NOT NULL
      AND order_estimated_delivery_date IS NOT NULL
      AND order_delivered_customer_date >= order_purchase_timestamp
),
delay_groups AS (
    SELECT
        CASE
            WHEN delay_days < 0 THEN 'Early'
            WHEN delay_days = 0 THEN 'On time'
            WHEN delay_days <= 3 THEN '1-3 days late'
            WHEN delay_days <= 7 THEN '4-7 days late'
            WHEN delay_days <= 14 THEN '8-14 days late'
            ELSE '15+ days late'
        END AS delivery_group
    FROM delivery
)
SELECT
    delivery_group,
    COUNT(*) AS orders_count,
    ROUND(
        100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2
    ) AS share_pct
FROM delay_groups
GROUP BY delivery_group
ORDER BY
    CASE delivery_group
        WHEN 'Early' THEN 1
        WHEN 'On time' THEN 2
        WHEN '1-3 days late' THEN 3
        WHEN '4-7 days late' THEN 4
        WHEN '8-14 days late' THEN 5
        ELSE 6
    END;


-- 6. Shipping costs by customer state

SELECT
    c.customer_state,
    COUNT(DISTINCT o.order_id) AS orders_count,
    ROUND(SUM(oi.price), 2) AS gmv,
    ROUND(SUM(oi.freight_value), 2) AS total_freight,
    ROUND(
        SUM(oi.freight_value)
        / COUNT(DISTINCT o.order_id), 2
    ) AS avg_freight_per_order,
    ROUND(
        100.0 * SUM(oi.freight_value)
        / NULLIF(SUM(oi.price), 0), 2
    ) AS freight_to_gmv_pct
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
JOIN order_items oi ON o.order_id = oi.order_id
WHERE o.order_status = 'delivered'
GROUP BY c.customer_state
ORDER BY avg_freight_per_order DESC;


-- 7. Shipping costs by product category

SELECT
    COALESCE(
        ct.product_category_name_english,
        p.product_category_name,
        'unknown'
    ) AS category,
    COUNT(*) AS items_sold,
    ROUND(AVG(oi.price), 2) AS avg_item_price,
    ROUND(AVG(oi.freight_value), 2) AS avg_freight,
    ROUND(
        100.0 * SUM(oi.freight_value)
        / NULLIF(SUM(oi.price), 0), 2
    ) AS freight_to_gmv_pct
FROM order_items oi
JOIN orders o ON oi.order_id = o.order_id
JOIN products p ON oi.product_id = p.product_id
LEFT JOIN category_translation ct
    ON p.product_category_name = ct.product_category_name
WHERE o.order_status = 'delivered'
GROUP BY 1
HAVING COUNT(*) >= 100
ORDER BY freight_to_gmv_pct DESC;


-- 8. Same-state vs interstate delivery
-- Only orders with a single seller are included.

WITH single_seller_orders AS (
    SELECT
        order_id,
        MIN(seller_id) AS seller_id,
        SUM(freight_value) AS freight
    FROM order_items
    GROUP BY order_id
    HAVING COUNT(DISTINCT seller_id) = 1
)
SELECT
    CASE
        WHEN c.customer_state = s.seller_state
            THEN 'Same state'
        ELSE 'Interstate'
    END AS delivery_type,
    COUNT(*) AS orders_count,
    ROUND(AVG(
        EXTRACT(EPOCH FROM (
            o.order_delivered_customer_date
            - o.order_purchase_timestamp
        )) / 86400.0
    ), 2) AS avg_delivery_days,
    ROUND(AVG(so.freight), 2) AS avg_freight,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE o.order_delivered_customer_date::date
                > o.order_estimated_delivery_date::date
        ) / COUNT(*), 2
    ) AS late_delivery_pct
FROM orders o
JOIN single_seller_orders so ON o.order_id = so.order_id
JOIN customers c ON o.customer_id = c.customer_id
JOIN sellers s ON so.seller_id = s.seller_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.order_estimated_delivery_date IS NOT NULL
  AND o.order_delivered_customer_date >= o.order_purchase_timestamp
  AND c.customer_state IS NOT NULL
  AND s.seller_state IS NOT NULL
GROUP BY 1;


-- 9. Sellers associated with late deliveries
-- Single-seller orders only.
-- Minimum sample: 100 delivered orders.

WITH single_seller_orders AS (
    SELECT
        order_id,
        MIN(seller_id) AS seller_id
    FROM order_items
    GROUP BY order_id
    HAVING COUNT(DISTINCT seller_id) = 1
)
SELECT
    so.seller_id,
    COUNT(*) AS orders_count,
    COUNT(*) FILTER (
        WHERE o.order_delivered_customer_date::date
            > o.order_estimated_delivery_date::date
    ) AS late_orders,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE o.order_delivered_customer_date::date
                > o.order_estimated_delivery_date::date
        ) / COUNT(*), 2
    ) AS late_delivery_pct
FROM orders o
JOIN single_seller_orders so ON o.order_id = so.order_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.order_estimated_delivery_date IS NOT NULL
  AND o.order_delivered_customer_date >= o.order_purchase_timestamp
GROUP BY so.seller_id
HAVING COUNT(*) >= 100
ORDER BY late_delivery_pct DESC
LIMIT 20;


-- 10. Black Friday delivery performance

WITH delivery AS (
    SELECT
        CASE
            WHEN order_purchase_timestamp::date = '2017-11-24'
                THEN 'Black Friday'
            ELSE 'Other November days'
        END AS period,
        EXTRACT(EPOCH FROM (
            order_delivered_customer_date
            - order_purchase_timestamp
        )) / 86400.0 AS delivery_days,
        order_delivered_customer_date::date
            - order_estimated_delivery_date::date AS delay_days
    FROM orders
    WHERE order_status = 'delivered'
      AND order_purchase_timestamp >= '2017-11-01'
      AND order_purchase_timestamp < '2017-12-01'
      AND order_delivered_customer_date IS NOT NULL
      AND order_estimated_delivery_date IS NOT NULL
      AND order_delivered_customer_date >= order_purchase_timestamp
)
SELECT
    period,
    COUNT(*) AS orders_count,
    ROUND(AVG(delivery_days), 2) AS avg_delivery_days,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE delay_days > 0)
        / COUNT(*), 2
    ) AS late_delivery_pct,
    ROUND(
        AVG(delay_days) FILTER (WHERE delay_days > 0), 2
    ) AS avg_delay_days
FROM delivery
GROUP BY period
ORDER BY period;
