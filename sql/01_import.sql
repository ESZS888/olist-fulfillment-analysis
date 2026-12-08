-- Keep source values as text until validated. COPY paths are client-side.
CREATE SCHEMA IF NOT EXISTS olist_phase2;
CREATE TABLE IF NOT EXISTS olist_phase2.raw_orders (
    order_id text PRIMARY KEY, customer_id text, order_status text,
    order_purchase_timestamp text, order_approved_at text,
    order_delivered_carrier_date text, order_delivered_customer_date text,
    order_estimated_delivery_date text
);
CREATE TABLE IF NOT EXISTS olist_phase2.raw_order_items (
    order_id text, order_item_id integer, product_id text, seller_id text,
    shipping_limit_date text, price text, freight_value text,
    PRIMARY KEY (order_id, order_item_id)
);
CREATE TABLE IF NOT EXISTS olist_phase2.raw_customers (
    customer_id text PRIMARY KEY, customer_unique_id text, customer_zip_code_prefix text,
    customer_city text, customer_state text
);
CREATE TABLE IF NOT EXISTS olist_phase2.raw_sellers (
    seller_id text PRIMARY KEY, seller_zip_code_prefix text, seller_city text, seller_state text
);
CREATE TABLE IF NOT EXISTS olist_phase2.raw_products (
    product_id text PRIMARY KEY, product_category_name text, product_name_lenght text,
    product_description_lenght text, product_photos_qty text, product_weight_g text,
    product_length_cm text, product_height_cm text, product_width_cm text
);

TRUNCATE olist_phase2.raw_orders, olist_phase2.raw_order_items, olist_phase2.raw_customers,
    olist_phase2.raw_sellers, olist_phase2.raw_products;

\copy olist_phase2.raw_orders FROM 'raw/olist_orders_dataset.csv' WITH (FORMAT csv, HEADER MATCH, ENCODING 'UTF8')
\copy olist_phase2.raw_order_items FROM 'raw/olist_order_items_dataset.csv' WITH (FORMAT csv, HEADER MATCH, ENCODING 'UTF8')
\copy olist_phase2.raw_customers FROM 'raw/olist_customers_dataset.csv' WITH (FORMAT csv, HEADER MATCH, ENCODING 'UTF8')
\copy olist_phase2.raw_sellers FROM 'raw/olist_sellers_dataset.csv' WITH (FORMAT csv, HEADER MATCH, ENCODING 'UTF8')
\copy olist_phase2.raw_products FROM 'raw/olist_products_dataset.csv' WITH (FORMAT csv, HEADER MATCH, ENCODING 'UTF8')

ANALYZE olist_phase2.raw_orders;
ANALYZE olist_phase2.raw_order_items;
ANALYZE olist_phase2.raw_customers;
ANALYZE olist_phase2.raw_sellers;
ANALYZE olist_phase2.raw_products;
