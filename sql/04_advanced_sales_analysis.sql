-- 1. Monthly sales growth (MoM and YoY)

WITH monthly_sales AS (
    SELECT
        DATE_TRUNC('month', o.order_purchase_timestamp)::date AS month,
        COUNT(DISTINCT o.order_id) AS orders_count,
        SUM(oi.price) AS gmv,
        SUM(oi.price) / COUNT(DISTINCT o.order_id) AS aov
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_purchase_timestamp >= '2017-01-01'
      AND o.order_purchase_timestamp < '2018-09-01'
    GROUP BY 1
),
comparison AS (
    SELECT
        *,
        LAG(gmv) OVER (ORDER BY month) AS previous_gmv,
        LAG(orders_count) OVER (ORDER BY month) AS previous_orders,
        LAG(aov) OVER (ORDER BY month) AS previous_aov,
        LAG(gmv, 12) OVER (ORDER BY month) AS last_year_gmv
    FROM monthly_sales
)
SELECT
    month,
    orders_count,
    ROUND(gmv, 2) AS gmv,
    ROUND(aov, 2) AS aov,
    ROUND(
        100.0 * (gmv - previous_gmv)
        / NULLIF(previous_gmv, 0), 2
    ) AS gmv_mom_pct,
    ROUND(
        100.0 * (orders_count - previous_orders)
        / NULLIF(previous_orders, 0), 2
    ) AS orders_mom_pct,
    ROUND(
        100.0 * (aov - previous_aov)
        / NULLIF(previous_aov, 0), 2
    ) AS aov_mom_pct,
    ROUND(
        100.0 * (gmv - last_year_gmv)
        / NULLIF(last_year_gmv, 0), 2
    ) AS gmv_yoy_pct
FROM comparison
ORDER BY month;


-- 2. Cumulative GMV

WITH monthly_sales AS (
    SELECT
        DATE_TRUNC('month', o.order_purchase_timestamp)::date AS month,
        SUM(oi.price) AS gmv
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY 1
)
SELECT
    month,
    ROUND(gmv, 2) AS monthly_gmv,
    ROUND(
        SUM(gmv) OVER (
            ORDER BY month
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ), 2
    ) AS cumulative_gmv
FROM monthly_sales
ORDER BY month;


-- 3. ABC analysis of product categories

WITH category_sales AS (
    SELECT
        COALESCE(
            ct.product_category_name_english,
            p.product_category_name,
            'unknown'
        ) AS category,
        SUM(oi.price) AS gmv,
        COUNT(*) AS items_sold,
        COUNT(DISTINCT o.order_id) AS orders_count
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    JOIN products p ON oi.product_id = p.product_id
    LEFT JOIN category_translation ct
        ON p.product_category_name = ct.product_category_name
    WHERE o.order_status = 'delivered'
    GROUP BY 1
),
category_shares AS (
    SELECT
        *,
        100.0 * gmv / SUM(gmv) OVER () AS share_pct,
        100.0 * SUM(gmv) OVER (
            ORDER BY gmv DESC, category
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) / SUM(gmv) OVER () AS cumulative_pct
    FROM category_sales
)
SELECT
    category,
    ROUND(gmv, 2) AS gmv,
    items_sold,
    orders_count,
    ROUND(share_pct, 2) AS share_pct,
    ROUND(cumulative_pct, 2) AS cumulative_pct,
    CASE
        WHEN cumulative_pct - share_pct < 80 THEN 'A'
        WHEN cumulative_pct - share_pct < 95 THEN 'B'
        ELSE 'C'
    END AS abc_class
FROM category_shares
ORDER BY gmv DESC, category;


-- 4. ABC analysis of sellers

WITH seller_sales AS (
    SELECT
        oi.seller_id,
        SUM(oi.price) AS gmv,
        COUNT(DISTINCT o.order_id) AS orders_count
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY oi.seller_id
),
seller_shares AS (
    SELECT
        *,
        100.0 * gmv / SUM(gmv) OVER () AS share_pct,
        100.0 * SUM(gmv) OVER (
            ORDER BY gmv DESC, seller_id
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) / SUM(gmv) OVER () AS cumulative_pct
    FROM seller_sales
),
seller_abc AS (
    SELECT
        *,
        CASE
            WHEN cumulative_pct - share_pct < 80 THEN 'A'
            WHEN cumulative_pct - share_pct < 95 THEN 'B'
            ELSE 'C'
        END AS abc_class
    FROM seller_shares
)
SELECT
    abc_class,
    COUNT(*) AS sellers_count,
    ROUND(
        100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2
    ) AS sellers_share_pct,
    ROUND(SUM(gmv), 2) AS total_gmv,
    ROUND(SUM(share_pct), 2) AS gmv_share_pct,
    ROUND(AVG(gmv), 2) AS avg_seller_gmv
FROM seller_abc
GROUP BY abc_class
ORDER BY abc_class;


-- 5. Seller concentration

WITH seller_sales AS (
    SELECT
        oi.seller_id,
        SUM(oi.price) AS gmv
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY oi.seller_id
),
ranked_sellers AS (
    SELECT
        *,
        ROW_NUMBER() OVER (
            ORDER BY gmv DESC, seller_id
        ) AS seller_rank
    FROM seller_sales
)
SELECT
    COUNT(*) AS active_sellers,
    ROUND(SUM(gmv), 2) AS total_gmv,
    ROUND(
        100.0 * SUM(gmv) FILTER (WHERE seller_rank <= 1)
        / SUM(gmv), 2
    ) AS top_1_share_pct,
    ROUND(
        100.0 * SUM(gmv) FILTER (WHERE seller_rank <= 10)
        / SUM(gmv), 2
    ) AS top_10_share_pct,
    ROUND(
        100.0 * SUM(gmv) FILTER (WHERE seller_rank <= 100)
        / SUM(gmv), 2
    ) AS top_100_share_pct,
    ROUND(
        100.0 * SUM(gmv) FILTER (WHERE seller_rank <= 500)
        / SUM(gmv), 2
    ) AS top_500_share_pct
FROM ranked_sellers;


-- 6. Daily sales in November 2017
-- Investigate the Black Friday sales peak

SELECT
    o.order_purchase_timestamp::date AS purchase_date,
    COUNT(DISTINCT o.order_id) AS orders_count,
    ROUND(SUM(oi.price), 2) AS gmv,
    ROUND(
        SUM(oi.price) / COUNT(DISTINCT o.order_id), 2
    ) AS aov
FROM orders o
JOIN order_items oi ON o.order_id = oi.order_id
WHERE o.order_status = 'delivered'
  AND o.order_purchase_timestamp >= '2017-11-01'
  AND o.order_purchase_timestamp < '2017-12-01'
GROUP BY 1
ORDER BY purchase_date;


-- 7. Sales by day of week

SELECT
    EXTRACT(ISODOW FROM o.order_purchase_timestamp) AS weekday_number,
    TO_CHAR(o.order_purchase_timestamp, 'FMDay') AS weekday,
    COUNT(DISTINCT o.order_id) AS orders_count,
    ROUND(SUM(oi.price), 2) AS gmv,
    ROUND(
        SUM(oi.price) / COUNT(DISTINCT o.order_id), 2
    ) AS aov
FROM orders o
JOIN order_items oi ON o.order_id = oi.order_id
WHERE o.order_status = 'delivered'
  AND o.order_purchase_timestamp >= '2017-01-01'
  AND o.order_purchase_timestamp < '2018-09-01'
GROUP BY 1, 2
ORDER BY weekday_number;


-- 8. Sales by hour of day

SELECT
    EXTRACT(HOUR FROM o.order_purchase_timestamp)::int AS purchase_hour,
    COUNT(DISTINCT o.order_id) AS orders_count,
    ROUND(SUM(oi.price), 2) AS gmv,
    ROUND(
        SUM(oi.price) / COUNT(DISTINCT o.order_id), 2
    ) AS aov
FROM orders o
JOIN order_items oi ON o.order_id = oi.order_id
WHERE o.order_status = 'delivered'
GROUP BY 1
ORDER BY purchase_hour;


-- 9. Shopping basket structure

WITH order_baskets AS (
    SELECT
        o.order_id,
        COUNT(*) AS items_count,
        COUNT(DISTINCT oi.product_id) AS unique_products,
        SUM(oi.price) AS order_value
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY o.order_id
),
basket_groups AS (
    SELECT
        CASE
            WHEN items_count = 1 THEN '1 item'
            WHEN items_count = 2 THEN '2 items'
            WHEN items_count = 3 THEN '3 items'
            ELSE '4+ items'
        END AS basket_size,
        *
    FROM order_baskets
)
SELECT
    basket_size,
    COUNT(*) AS orders_count,
    ROUND(
        100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2
    ) AS orders_share_pct,
    ROUND(SUM(order_value), 2) AS gmv,
    ROUND(AVG(order_value), 2) AS aov,
    ROUND(AVG(unique_products), 2) AS avg_unique_products
FROM basket_groups
GROUP BY basket_size
ORDER BY basket_size;


-- 10. Order value distribution

WITH order_totals AS (
    SELECT
        o.order_id,
        SUM(oi.price) AS order_value
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id
    WHERE o.order_status = 'delivered'
    GROUP BY o.order_id
)
SELECT
    ROUND(MIN(order_value), 2) AS min_order_value,
    ROUND(AVG(order_value), 2) AS mean_order_value,
    ROUND(
        PERCENTILE_CONT(0.25)
        WITHIN GROUP (ORDER BY order_value)::numeric, 2
    ) AS p25,
    ROUND(
        PERCENTILE_CONT(0.50)
        WITHIN GROUP (ORDER BY order_value)::numeric, 2
    ) AS median,
    ROUND(
        PERCENTILE_CONT(0.75)
        WITHIN GROUP (ORDER BY order_value)::numeric, 2
    ) AS p75,
    ROUND(
        PERCENTILE_CONT(0.90)
        WITHIN GROUP (ORDER BY order_value)::numeric, 2
    ) AS p90,
    ROUND(
        PERCENTILE_CONT(0.99)
        WITHIN GROUP (ORDER BY order_value)::numeric, 2
    ) AS p99,
    ROUND(MAX(order_value), 2) AS max_order_value
FROM order_totals;