

-- 1. Monthly cohort retention

WITH customer_activity AS (
    SELECT DISTINCT
        c.customer_unique_id,
        DATE_TRUNC(
            'month', o.order_purchase_timestamp
        )::date AS activity_month
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
      AND o.order_purchase_timestamp < '2018-09-01'
),
first_purchase AS (
    SELECT
        customer_unique_id,
        MIN(activity_month) AS cohort_month
    FROM customer_activity
    GROUP BY customer_unique_id
),
cohort_sizes AS (
    SELECT
        cohort_month,
        COUNT(*) AS cohort_size
    FROM first_purchase
    GROUP BY cohort_month
),
cohort_activity AS (
    SELECT
        fp.cohort_month,
        (
            EXTRACT(YEAR FROM ca.activity_month)
            - EXTRACT(YEAR FROM fp.cohort_month)
        ) * 12
        + EXTRACT(MONTH FROM ca.activity_month)
        - EXTRACT(MONTH FROM fp.cohort_month)
            AS month_number,
        COUNT(*) AS active_customers
    FROM customer_activity ca
    JOIN first_purchase fp
        ON ca.customer_unique_id = fp.customer_unique_id
    GROUP BY 1, 2
),
cohort_grid AS (
    SELECT
        cs.cohort_month,
        cs.cohort_size,
        gs.month_number
    FROM cohort_sizes cs
    CROSS JOIN GENERATE_SERIES(0, 12) AS gs(month_number)
    WHERE cs.cohort_month >= '2017-01-01'
      AND cs.cohort_month
          + gs.month_number * INTERVAL '1 month'
          <= DATE '2018-08-01'
)
SELECT
    cg.cohort_month,
    cg.month_number,
    cg.cohort_size,
    COALESCE(ca.active_customers, 0) AS active_customers,
    ROUND(
        100.0 * COALESCE(ca.active_customers, 0)
        / cg.cohort_size, 2
    ) AS retention_pct
FROM cohort_grid cg
LEFT JOIN cohort_activity ca
    ON cg.cohort_month = ca.cohort_month
   AND cg.month_number = ca.month_number
ORDER BY cg.cohort_month, cg.month_number;


-- 2. Repeat purchase within 30, 60 and 90 days
-- Only customers with a complete observation window.

WITH customer_history AS (
    SELECT
        c.customer_unique_id,
        o.order_purchase_timestamp AS purchase_time,
        ROW_NUMBER() OVER (
            PARTITION BY c.customer_unique_id
            ORDER BY o.order_purchase_timestamp, o.order_id
        ) AS purchase_number
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
      AND o.order_purchase_timestamp < '2018-09-01'
),
customer_dates AS (
    SELECT
        customer_unique_id,
        MIN(purchase_time) AS first_purchase,
        MIN(purchase_time) FILTER (
            WHERE purchase_number = 2
        ) AS second_purchase
    FROM customer_history
    GROUP BY customer_unique_id
),
windows AS (
    SELECT UNNEST(ARRAY[30, 60, 90]) AS window_days
)
SELECT
    w.window_days,
    COUNT(*) AS eligible_customers,
    COUNT(*) FILTER (
        WHERE cd.second_purchase <= cd.first_purchase
            + w.window_days * INTERVAL '1 day'
    ) AS repeat_customers,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE cd.second_purchase <= cd.first_purchase
                + w.window_days * INTERVAL '1 day'
        ) / NULLIF(COUNT(*), 0), 2
    ) AS repeat_purchase_pct
FROM customer_dates cd
CROSS JOIN windows w
WHERE cd.first_purchase
    + w.window_days * INTERVAL '1 day'
    < TIMESTAMP '2018-09-01'
GROUP BY w.window_days
ORDER BY w.window_days;
