"""Export Olist analytical datasets for DataLens."""
import os
from pathlib import Path
import pandas as pd
from sqlalchemy import create_engine, URL

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data' / 'processed' / 'dashboard'
OUT.mkdir(parents=True, exist_ok=True)
engine = create_engine(URL.create('postgresql+psycopg2', username=os.getenv('PGUSER','analyst'), password=os.getenv('PGPASSWORD','analyst_local'), host=os.getenv('PGHOST','localhost'), port=int(os.getenv('PGPORT','5435')), database=os.getenv('PGDATABASE','olist')))
queries = {
    'orders': '''SELECT order_id, customer_unique_id, customer_state, purchase_date, purchase_month, items_count, gmv, freight, delivery_days, delay_days, is_late::int AS late_flag, review_score, is_negative_review::int AS negative_review_flag, CASE WHEN delay_days IS NULL THEN 'Unknown' WHEN delay_days <= 0 THEN 'On time or early' WHEN delay_days <= 3 THEN '1-3 days late' WHEN delay_days <= 7 THEN '4-7 days late' WHEN delay_days <= 14 THEN '8-14 days late' ELSE '15+ days late' END AS delay_group FROM analytics.order_fact WHERE order_status='delivered' ''',
    'items': "SELECT order_id, order_item_id, product_id, seller_id, purchase_date, purchase_month, customer_state, seller_state, category, price, freight_value FROM analytics.item_fact WHERE order_status='delivered'",
    'sellers': 'SELECT * FROM analytics.seller_summary',
    'customers': '''WITH rfm AS (SELECT *, (SELECT MAX(last_purchase_date)+1 FROM analytics.customer_summary)-last_purchase_date AS recency FROM analytics.customer_summary), threshold AS (SELECT percentile_cont(0.8) WITHIN GROUP (ORDER BY monetary) AS high_value FROM rfm) SELECT rfm.*, CASE WHEN recency<=90 AND frequency>=2 AND monetary>=high_value THEN 'Champions' WHEN recency<=180 AND frequency>=2 THEN 'Active repeat' WHEN frequency>=2 THEN 'At risk repeat' WHEN recency<=90 THEN 'Recent one-time' WHEN recency<=180 THEN 'One-time potential' ELSE 'Inactive one-time' END AS segment FROM rfm CROSS JOIN threshold''',
    'cohorts': '''WITH activity AS (SELECT DISTINCT customer_unique_id,purchase_month AS month FROM analytics.order_fact WHERE order_status='delivered' AND purchase_date<'2018-09-01'), firsts AS (SELECT customer_unique_id,MIN(month) AS cohort_month FROM activity GROUP BY 1), sizes AS (SELECT cohort_month,COUNT(*) AS cohort_size FROM firsts GROUP BY 1), counts AS (SELECT f.cohort_month, ((EXTRACT(YEAR FROM a.month)-EXTRACT(YEAR FROM f.cohort_month))*12+EXTRACT(MONTH FROM a.month)-EXTRACT(MONTH FROM f.cohort_month))::int AS month_number,COUNT(*) AS active_customers FROM activity a JOIN firsts f USING(customer_unique_id) GROUP BY 1,2) SELECT s.cohort_month,g.month_number,s.cohort_size,COALESCE(c.active_customers,0) AS active_customers,ROUND(100.0*COALESCE(c.active_customers,0)/s.cohort_size,4) AS retention_pct FROM sizes s CROSS JOIN generate_series(0,12) AS g(month_number) LEFT JOIN counts c ON c.cohort_month=s.cohort_month AND c.month_number=g.month_number WHERE s.cohort_month>='2017-01-01' AND s.cohort_month+g.month_number*interval '1 month'<=DATE '2018-08-01' ORDER BY 1,2'''
}
with engine.connect() as conn:
    for name, query in queries.items():
        df = pd.read_sql_query(query, conn)
        path = OUT / f'{name}.csv'
        df.to_csv(path, index=False, encoding='utf-8')
        print(f'{name}: {len(df):,} rows -> {path} ({path.stat().st_size/1024**2:.2f} MB)')
engine.dispose()
