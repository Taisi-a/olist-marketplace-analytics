
BEGIN;

CREATE SCHEMA IF NOT EXISTS analytics;


-- 1. Latest valid review per order

CREATE OR REPLACE VIEW analytics.latest_reviews AS
SELECT DISTINCT ON (order_id)
    order_id,
    review_score,
    review_comment_title,
    review_comment_message,
    review_answer_timestamp
FROM reviews
WHERE review_score BETWEEN 1 AND 5
ORDER BY
    order_id,
    review_answer_timestamp DESC NULLS LAST,
    review_creation_date DESC NULLS LAST,
    review_id;


-- 2. Order-level analytical dataset
-- Grain: one row per order.

CREATE OR REPLACE VIEW analytics.order_fact AS
WITH item_totals AS (
    SELECT
        order_id,
        COUNT(*) AS items_count,
        COUNT(DISTINCT product_id) AS unique_products,
        COUNT(DISTINCT seller_id) AS sellers_count,
        SUM(price) AS gmv,
        SUM(freight_value) AS freight
    FROM order_items
    GROUP BY order_id
),
payment_totals AS (
    SELECT
        order_id,
        SUM(payment_value) AS payment_value
    FROM payments
    GROUP BY order_id
)
SELECT
    o.order_id,
    o.customer_id,
    c.customer_unique_id,
    c.customer_state,
    c.customer_city,
    o.order_status,
    o.order_purchase_timestamp,
    o.order_purchase_timestamp::date AS purchase_date,
    DATE_TRUNC(
        'month', o.order_purchase_timestamp
    )::date AS purchase_month,
    o.order_approved_at,
    o.order_delivered_carrier_date,
    o.order_delivered_customer_date,
    o.order_estimated_delivery_date,
    COALESCE(it.items_count, 0) AS items_count,
    COALESCE(it.unique_products, 0) AS unique_products,
    COALESCE(it.sellers_count, 0) AS sellers_count,
    it.gmv,
    it.freight,
    pt.payment_value,
    r.review_score,

    CASE
        WHEN o.order_status = 'delivered'
         AND o.order_delivered_customer_date
             >= o.order_purchase_timestamp
        THEN EXTRACT(EPOCH FROM (
            o.order_delivered_customer_date
            - o.order_purchase_timestamp
        )) / 86400.0
    END AS delivery_days,

    CASE
        WHEN o.order_status = 'delivered'
         AND o.order_delivered_customer_date
             >= o.order_purchase_timestamp
        THEN o.order_delivered_customer_date::date
             - o.order_estimated_delivery_date::date
    END AS delay_days,

    CASE
        WHEN o.order_status = 'delivered'
         AND o.order_delivered_customer_date
             >= o.order_purchase_timestamp
         AND o.order_estimated_delivery_date IS NOT NULL
        THEN o.order_delivered_customer_date::date
             > o.order_estimated_delivery_date::date
    END AS is_late,

    CASE
        WHEN r.review_score IS NOT NULL
        THEN r.review_score <= 2
    END AS is_negative_review

FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
LEFT JOIN item_totals it ON o.order_id = it.order_id
LEFT JOIN payment_totals pt ON o.order_id = pt.order_id
LEFT JOIN analytics.latest_reviews r
    ON o.order_id = r.order_id;


-- 3. Item-level analytical dataset
-- Grain: one row per order item.

CREATE OR REPLACE VIEW analytics.item_fact AS
SELECT
    oi.order_id,
    oi.order_item_id,
    oi.product_id,
    oi.seller_id,
    o.order_status,
    o.order_purchase_timestamp::date AS purchase_date,
    DATE_TRUNC(
        'month', o.order_purchase_timestamp
    )::date AS purchase_month,
    c.customer_state,
    s.seller_state,
    COALESCE(
        ct.product_category_name_english,
        p.product_category_name,
        'unknown'
    ) AS category,
    oi.price,
    oi.freight_value,
    p.product_weight_g,
    p.product_length_cm,
    p.product_height_cm,
    p.product_width_cm
FROM order_items oi
JOIN orders o ON oi.order_id = o.order_id
JOIN customers c ON o.customer_id = c.customer_id
JOIN sellers s ON oi.seller_id = s.seller_id
JOIN products p ON oi.product_id = p.product_id
LEFT JOIN category_translation ct
    ON p.product_category_name = ct.product_category_name;


-- 4. Monthly business metrics

CREATE OR REPLACE VIEW analytics.monthly_sales AS
SELECT
    purchase_month,
    COUNT(*) AS delivered_orders,
    COUNT(DISTINCT customer_unique_id) AS customers_count,
    SUM(items_count) AS items_sold,
    ROUND(SUM(gmv), 2) AS gmv,
    ROUND(AVG(gmv), 2) AS aov,
    ROUND(SUM(freight), 2) AS total_freight,
    ROUND(AVG(delivery_days), 2) AS avg_delivery_days,
    COUNT(is_late) AS valid_delivery_orders,
    COUNT(*) FILTER (WHERE is_late) AS late_orders,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE is_late)
        / NULLIF(COUNT(is_late), 0), 2
    ) AS late_delivery_pct,
    COUNT(review_score) AS reviewed_orders,
    ROUND(AVG(review_score), 2) AS avg_review_score,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE is_negative_review)
        / NULLIF(COUNT(review_score), 0), 2
    ) AS negative_review_pct
FROM analytics.order_fact
WHERE order_status = 'delivered'
GROUP BY purchase_month;


-- 5. Product category performance

CREATE OR REPLACE VIEW analytics.category_summary AS
SELECT
    category,
    COUNT(*) AS items_sold,
    COUNT(DISTINCT order_id) AS orders_count,
    COUNT(DISTINCT product_id) AS products_sold,
    COUNT(DISTINCT seller_id) AS active_sellers,
    ROUND(SUM(price), 2) AS gmv,
    ROUND(AVG(price), 2) AS avg_item_price,
    ROUND(SUM(freight_value), 2) AS total_freight,
    ROUND(
        100.0 * SUM(freight_value)
        / NULLIF(SUM(price), 0), 2
    ) AS freight_to_gmv_pct
FROM analytics.item_fact
WHERE order_status = 'delivered'
GROUP BY category;


-- 6. Regional business performance

CREATE OR REPLACE VIEW analytics.state_summary AS
SELECT
    customer_state,
    COUNT(*) AS delivered_orders,
    COUNT(DISTINCT customer_unique_id) AS customers_count,
    ROUND(SUM(gmv), 2) AS gmv,
    ROUND(AVG(gmv), 2) AS aov,
    ROUND(AVG(freight), 2) AS avg_freight,
    ROUND(AVG(delivery_days), 2) AS avg_delivery_days,
    COUNT(is_late) AS valid_delivery_orders,
    COUNT(*) FILTER (WHERE is_late) AS late_orders,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE is_late)
        / NULLIF(COUNT(is_late), 0), 2
    ) AS late_delivery_pct,
    COUNT(review_score) AS reviewed_orders,
    ROUND(AVG(review_score), 2) AS avg_review_score
FROM analytics.order_fact
WHERE order_status = 'delivered'
GROUP BY customer_state;


-- 7. Customer-level analytical dataset

CREATE OR REPLACE VIEW analytics.customer_summary AS
SELECT
    customer_unique_id,
    MIN(purchase_date) AS first_purchase_date,
    MAX(purchase_date) AS last_purchase_date,
    COUNT(*) AS frequency,
    SUM(items_count) AS items_purchased,
    ROUND(SUM(gmv), 2) AS monetary,
    ROUND(AVG(gmv), 2) AS aov,
    ROUND(AVG(review_score), 2) AS avg_review_score,
    COUNT(*) FILTER (WHERE is_late) AS late_orders,
    COUNT(*) > 1 AS is_repeat_customer
FROM analytics.order_fact
WHERE order_status = 'delivered'
GROUP BY customer_unique_id;


-- 8. Seller-level analytical dataset

CREATE OR REPLACE VIEW analytics.seller_summary AS
WITH seller_sales AS (
    SELECT
        seller_id,
        seller_state,
        COUNT(*) AS items_sold,
        COUNT(DISTINCT order_id) AS orders_count,
        SUM(price) AS gmv
    FROM analytics.item_fact
    WHERE order_status = 'delivered'
    GROUP BY seller_id, seller_state
),
seller_shares AS (
    SELECT
        *,
        100.0 * gmv / SUM(gmv) OVER () AS share_pct,
        100.0 * SUM(gmv) OVER (
            ORDER BY gmv DESC, seller_id
            ROWS BETWEEN UNBOUNDED PRECEDING
                AND CURRENT ROW
        ) / SUM(gmv) OVER () AS cumulative_pct
    FROM seller_sales
)
SELECT
    *,
    CASE
        WHEN cumulative_pct - share_pct < 80 THEN 'A'
        WHEN cumulative_pct - share_pct < 95 THEN 'B'
        ELSE 'C'
    END AS abc_class
FROM seller_shares;

COMMIT;


-- 9. Validate analytical views

SELECT
    COUNT(*) AS order_rows,
    COUNT(DISTINCT order_id) AS unique_orders
FROM analytics.order_fact;

SELECT
    COUNT(*) AS delivered_orders,
    ROUND(SUM(gmv), 2) AS total_gmv,
    ROUND(AVG(gmv), 2) AS aov
FROM analytics.order_fact
WHERE order_status = 'delivered';

SELECT
    COUNT(*) AS item_rows,
    COUNT(DISTINCT (order_id, order_item_id))
        AS unique_items
FROM analytics.item_fact;

SELECT
    ROUND(SUM(gmv), 2) AS category_gmv
FROM analytics.category_summary;

SELECT
    ROUND(SUM(monetary), 2) AS customer_gmv
FROM analytics.customer_summary;

SELECT
    ROUND(SUM(gmv), 2) AS seller_gmv
FROM analytics.seller_summary;
