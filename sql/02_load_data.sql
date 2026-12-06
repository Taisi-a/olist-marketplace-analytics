
BEGIN;

\copy customers FROM '/data/olist_customers_dataset.csv' WITH (FORMAT csv, HEADER true);

\copy sellers FROM '/data/olist_sellers_dataset.csv' WITH (FORMAT csv, HEADER true);

\copy products FROM '/data/olist_products_dataset.csv' WITH (FORMAT csv, HEADER true);

\copy category_translation FROM '/data/product_category_name_translation.csv' WITH (FORMAT csv, HEADER true);

\copy orders FROM '/data/olist_orders_dataset.csv' WITH (FORMAT csv, HEADER true);

\copy order_items FROM '/data/olist_order_items_dataset.csv' WITH (FORMAT csv, HEADER true);

\copy payments FROM '/data/olist_order_payments_dataset.csv' WITH (FORMAT csv, HEADER true);

\copy reviews FROM '/data/olist_order_reviews_dataset.csv' WITH (FORMAT csv, HEADER true);

\copy geolocation FROM '/data/olist_geolocation_dataset.csv' WITH (FORMAT csv, HEADER true);

COMMIT;
