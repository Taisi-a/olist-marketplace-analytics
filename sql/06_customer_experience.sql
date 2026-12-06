
-- 1. Overall customer satisfaction

WITH latest_reviews AS (
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score
    FROM reviews
    WHERE review_score BETWEEN 1 AND 5
    ORDER BY
        order_id,
        review_answer_timestamp DESC NULLS LAST,
        review_creation_date DESC NULLS LAST,
        review_id
)
SELECT
    COUNT(*) AS reviewed_orders,
    ROUND(AVG(review_score), 2) AS avg_review_score,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE review_score >= 4)
        / COUNT(*), 2
    ) AS positive_review_pct,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE review_score <= 2)
        / COUNT(*), 2
    ) AS negative_review_pct
FROM latest_reviews;


-- 2. Review score distribution

WITH latest_reviews AS (
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score
    FROM reviews
    WHERE review_score BETWEEN 1 AND 5
    ORDER BY
        order_id,
        review_answer_timestamp DESC NULLS LAST,
        review_creation_date DESC NULLS LAST,
        review_id
)
SELECT
    review_score,
    COUNT(*) AS reviews_count,
    ROUND(
        100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2
    ) AS share_pct
FROM latest_reviews
GROUP BY review_score
ORDER BY review_score;


-- 3. Review scores by order status

WITH latest_reviews AS (
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score
    FROM reviews
    WHERE review_score BETWEEN 1 AND 5
    ORDER BY
        order_id,
        review_answer_timestamp DESC NULLS LAST,
        review_creation_date DESC NULLS LAST,
        review_id
)
SELECT
    o.order_status,
    COUNT(*) AS total_orders,
    COUNT(r.order_id) AS reviewed_orders,
    ROUND(
        100.0 * COUNT(r.order_id) / COUNT(*), 2
    ) AS review_coverage_pct,
    ROUND(AVG(r.review_score), 2) AS avg_review_score
FROM orders o
LEFT JOIN latest_reviews r ON o.order_id = r.order_id
GROUP BY o.order_status
ORDER BY total_orders DESC;


-- 4. Delivery performance and customer satisfaction

WITH latest_reviews AS (
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score
    FROM reviews
    WHERE review_score BETWEEN 1 AND 5
    ORDER BY
        order_id,
        review_answer_timestamp DESC NULLS LAST,
        review_creation_date DESC NULLS LAST,
        review_id
)
SELECT
    CASE
        WHEN o.order_delivered_customer_date::date
            <= o.order_estimated_delivery_date::date
            THEN 'On time or early'
        ELSE 'Late'
    END AS delivery_status,
    COUNT(*) AS reviewed_orders,
    ROUND(AVG(r.review_score), 2) AS avg_review_score,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE r.review_score <= 2)
        / COUNT(*), 2
    ) AS negative_review_pct
FROM orders o
JOIN latest_reviews r ON o.order_id = r.order_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.order_estimated_delivery_date IS NOT NULL
  AND o.order_delivered_customer_date >= o.order_purchase_timestamp
GROUP BY 1;


-- 5. Delay severity and review score

WITH latest_reviews AS (
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score
    FROM reviews
    WHERE review_score BETWEEN 1 AND 5
    ORDER BY
        order_id,
        review_answer_timestamp DESC NULLS LAST,
        review_creation_date DESC NULLS LAST,
        review_id
),
delivery AS (
    SELECT
        r.review_score,
        o.order_delivered_customer_date::date
            - o.order_estimated_delivery_date::date AS delay_days
    FROM orders o
    JOIN latest_reviews r ON o.order_id = r.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND o.order_estimated_delivery_date IS NOT NULL
      AND o.order_delivered_customer_date >= o.order_purchase_timestamp
),
delay_groups AS (
    SELECT
        review_score,
        CASE
            WHEN delay_days <= 0 THEN 'On time or early'
            WHEN delay_days <= 3 THEN '1-3 days late'
            WHEN delay_days <= 7 THEN '4-7 days late'
            WHEN delay_days <= 14 THEN '8-14 days late'
            ELSE '15+ days late'
        END AS delay_group
    FROM delivery
)
SELECT
    delay_group,
    COUNT(*) AS reviewed_orders,
    ROUND(AVG(review_score), 2) AS avg_review_score,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE review_score = 1)
        / COUNT(*), 2
    ) AS one_star_pct
FROM delay_groups
GROUP BY delay_group
ORDER BY
    CASE delay_group
        WHEN 'On time or early' THEN 1
        WHEN '1-3 days late' THEN 2
        WHEN '4-7 days late' THEN 3
        WHEN '8-14 days late' THEN 4
        ELSE 5
    END;


-- 6. Monthly customer satisfaction

WITH latest_reviews AS (
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score
    FROM reviews
    WHERE review_score BETWEEN 1 AND 5
    ORDER BY
        order_id,
        review_answer_timestamp DESC NULLS LAST,
        review_creation_date DESC NULLS LAST,
        review_id
)
SELECT
    DATE_TRUNC('month', o.order_purchase_timestamp)::date AS month,
    COUNT(*) AS reviewed_orders,
    ROUND(AVG(r.review_score), 2) AS avg_review_score,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE r.review_score <= 2)
        / COUNT(*), 2
    ) AS negative_review_pct
FROM orders o
JOIN latest_reviews r ON o.order_id = r.order_id
WHERE o.order_purchase_timestamp >= '2017-01-01'
  AND o.order_purchase_timestamp < '2018-09-01'
GROUP BY 1
ORDER BY month;


-- 7. Customer satisfaction by state

WITH latest_reviews AS (
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score
    FROM reviews
    WHERE review_score BETWEEN 1 AND 5
    ORDER BY
        order_id,
        review_answer_timestamp DESC NULLS LAST,
        review_creation_date DESC NULLS LAST,
        review_id
)
SELECT
    c.customer_state,
    COUNT(*) AS reviewed_orders,
    ROUND(AVG(r.review_score), 2) AS avg_review_score,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE r.review_score <= 2)
        / COUNT(*), 2
    ) AS negative_review_pct
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
JOIN latest_reviews r ON o.order_id = r.order_id
WHERE o.order_status = 'delivered'
GROUP BY c.customer_state
ORDER BY avg_review_score;


-- 8. Product categories and customer satisfaction
-- One observation per order-category pair.

WITH latest_reviews AS (
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score
    FROM reviews
    WHERE review_score BETWEEN 1 AND 5
    ORDER BY
        order_id,
        review_answer_timestamp DESC NULLS LAST,
        review_creation_date DESC NULLS LAST,
        review_id
),
order_categories AS (
    SELECT DISTINCT
        oi.order_id,
        COALESCE(
            ct.product_category_name_english,
            p.product_category_name,
            'unknown'
        ) AS category
    FROM order_items oi
    JOIN products p ON oi.product_id = p.product_id
    LEFT JOIN category_translation ct
        ON p.product_category_name = ct.product_category_name
)
SELECT
    oc.category,
    COUNT(*) AS reviewed_orders,
    ROUND(AVG(r.review_score), 2) AS avg_review_score,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE r.review_score <= 2)
        / COUNT(*), 2
    ) AS negative_review_pct
FROM order_categories oc
JOIN orders o ON oc.order_id = o.order_id
JOIN latest_reviews r ON oc.order_id = r.order_id
WHERE o.order_status = 'delivered'
GROUP BY oc.category
HAVING COUNT(*) >= 100
ORDER BY avg_review_score;


-- 9. Shipping cost and customer satisfaction

WITH latest_reviews AS (
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score
    FROM reviews
    WHERE review_score BETWEEN 1 AND 5
    ORDER BY
        order_id,
        review_answer_timestamp DESC NULLS LAST,
        review_creation_date DESC NULLS LAST,
        review_id
),
order_costs AS (
    SELECT
        order_id,
        SUM(price) AS order_value,
        SUM(freight_value) AS freight
    FROM order_items
    GROUP BY order_id
    HAVING SUM(price) > 0
),
freight_groups AS (
    SELECT
        r.review_score,
        CASE
            WHEN oc.freight / oc.order_value <= 0.10 THEN '0-10%'
            WHEN oc.freight / oc.order_value <= 0.20 THEN '10-20%'
            WHEN oc.freight / oc.order_value <= 0.30 THEN '20-30%'
            WHEN oc.freight / oc.order_value <= 0.50 THEN '30-50%'
            ELSE '50%+'
        END AS freight_group
    FROM order_costs oc
    JOIN orders o ON oc.order_id = o.order_id
    JOIN latest_reviews r ON oc.order_id = r.order_id
    WHERE o.order_status = 'delivered'
)
SELECT
    freight_group,
    COUNT(*) AS reviewed_orders,
    ROUND(AVG(review_score), 2) AS avg_review_score,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE review_score <= 2)
        / COUNT(*), 2
    ) AS negative_review_pct
FROM freight_groups
GROUP BY freight_group
ORDER BY
    CASE freight_group
        WHEN '0-10%' THEN 1
        WHEN '10-20%' THEN 2
        WHEN '20-30%' THEN 3
        WHEN '30-50%' THEN 4
        ELSE 5
    END;


-- 10. Correlation between delivery and review scores

WITH latest_reviews AS (
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score
    FROM reviews
    WHERE review_score BETWEEN 1 AND 5
    ORDER BY
        order_id,
        review_answer_timestamp DESC NULLS LAST,
        review_creation_date DESC NULLS LAST,
        review_id
),
delivery_reviews AS (
    SELECT
        r.review_score,
        EXTRACT(EPOCH FROM (
            o.order_delivered_customer_date
            - o.order_purchase_timestamp
        )) / 86400.0 AS delivery_days,
        o.order_delivered_customer_date::date
            - o.order_estimated_delivery_date::date AS delay_days
    FROM orders o
    JOIN latest_reviews r ON o.order_id = r.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND o.order_estimated_delivery_date IS NOT NULL
      AND o.order_delivered_customer_date >= o.order_purchase_timestamp
)
SELECT
    COUNT(*) AS observations,
    ROUND(
        CORR(delivery_days, review_score)::numeric, 4
    ) AS delivery_time_score_correlation,
    ROUND(
        CORR(delay_days, review_score)::numeric, 4
    ) AS delay_score_correlation
FROM delivery_reviews;
