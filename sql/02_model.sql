-- Keep invalid input as NULL instead of inventing timestamps or amounts.
CREATE OR REPLACE FUNCTION olist_phase2.parse_timestamp(value text)
RETURNS timestamp LANGUAGE sql STABLE STRICT AS $$
    SELECT CASE
        WHEN btrim(value) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}$'
         AND pg_input_is_valid(btrim(value), 'timestamp without time zone')
        THEN btrim(value)::timestamp
    END
$$;

CREATE OR REPLACE FUNCTION olist_phase2.nonnegative_number(value text)
RETURNS numeric LANGUAGE sql IMMUTABLE STRICT AS $$
    SELECT CASE
        WHEN pg_input_is_valid(btrim(value), 'numeric')
        THEN CASE
            WHEN btrim(value)::numeric >= 0 AND btrim(value)::numeric < 'Infinity'::numeric
            THEN btrim(value)::numeric
        END
    END
$$;

-- One row per order with item rows. Dimensions have unique keys.
CREATE OR REPLACE VIEW olist_phase2.order_item_summary AS
WITH item_values AS (
    SELECT i.order_id, s.seller_id,
        olist_phase2.nonnegative_number(i.freight_value) AS freight,
        olist_phase2.nonnegative_number(p.product_weight_g) AS item_weight
    FROM olist_phase2.raw_order_items AS i
    LEFT JOIN olist_phase2.raw_sellers AS s ON s.seller_id = i.seller_id
    LEFT JOIN olist_phase2.raw_products AS p ON p.product_id = i.product_id
)
SELECT order_id, count(*)::integer AS item_count,
    count(DISTINCT seller_id)::integer AS known_seller_count,
    count(*) FILTER (WHERE seller_id IS NULL)::integer AS unknown_seller_item_count,
    CASE WHEN count(DISTINCT seller_id) = 1 AND count(seller_id) = count(*)
        THEN min(seller_id) END AS sole_seller_id,
    CASE WHEN count(freight) = count(*) THEN sum(freight) END AS freight_brl,
    CASE WHEN count(*) FILTER (WHERE item_weight > 0) = count(*)
        THEN sum(item_weight) END AS product_weight_g
FROM item_values
GROUP BY order_id;

-- The purchase timestamp defines the reporting window. Keep the order on the left side.
CREATE TEMP TABLE phase2_order_fact_build ON COMMIT DROP AS
WITH timestamps AS MATERIALIZED (
    SELECT order_id, customer_id, order_status,
        olist_phase2.parse_timestamp(order_purchase_timestamp) AS purchase_at,
        olist_phase2.parse_timestamp(order_approved_at) AS approved_at,
        olist_phase2.parse_timestamp(order_delivered_carrier_date) AS carrier_handoff_at,
        olist_phase2.parse_timestamp(order_delivered_customer_date) AS delivered_at,
        olist_phase2.parse_timestamp(order_estimated_delivery_date)::date AS estimated_delivery_date
    FROM olist_phase2.raw_orders
), orders_in_scope AS (
    SELECT *, coalesce(order_status = 'delivered' AND delivered_at >= purchase_at, false) AS duration_eligible
    FROM timestamps
    WHERE purchase_at >= DATE '2017-01-01' AND purchase_at < DATE '2018-09-01'
), flags AS (
    SELECT *,
        duration_eligible AND coalesce(estimated_delivery_date >= purchase_at::date, false) AS otd_eligible,
        duration_eligible AND coalesce(carrier_handoff_at BETWEEN purchase_at AND delivered_at, false) AS split_eligible
    FROM orders_in_scope
)
SELECT f.order_id, 1 AS order_count, f.order_status, f.customer_id,
    f.purchase_at, f.purchase_at::date AS purchase_date,
    to_char(f.purchase_at, 'YYYY-MM') AS purchase_month,
    f.approved_at, f.carrier_handoff_at, f.delivered_at, f.estimated_delivery_date,
    c.customer_state,
    coalesce(i.item_count, 0) AS item_count,
    coalesce(i.known_seller_count, 0) AS known_seller_count,
    coalesce(i.unknown_seller_item_count, 0) AS unknown_seller_item_count,
    i.sole_seller_id, s.seller_state,
    f.duration_eligible::integer AS duration_eligible_flag,
    f.otd_eligible::integer AS otd_eligible_flag,
    (f.otd_eligible AND coalesce(f.delivered_at::date <= f.estimated_delivery_date, false))::integer AS on_time_flag,
    (f.otd_eligible AND coalesce(f.delivered_at::date > f.estimated_delivery_date, false))::integer AS late_flag,
    CASE WHEN f.otd_eligible AND f.delivered_at::date > f.estimated_delivery_date
        THEN f.delivered_at::date - f.estimated_delivery_date END AS late_days,
    coalesce(f.order_status = 'canceled', false)::integer AS canceled_flag,
    f.split_eligible::integer AS split_eligible_flag,
    CASE WHEN f.duration_eligible
        THEN extract(epoch FROM f.delivered_at - f.purchase_at) / 86400 END AS delivery_days,
    CASE WHEN f.split_eligible
        THEN extract(epoch FROM f.carrier_handoff_at - f.purchase_at) / 86400 END AS purchase_to_handoff_days,
    CASE WHEN f.split_eligible
        THEN extract(epoch FROM f.delivered_at - f.carrier_handoff_at) / 86400 END AS handoff_to_delivery_days,
    i.freight_brl,
    (f.otd_eligible AND i.freight_brl IS NOT NULL)::integer AS freight_comparable_flag,
    CASE WHEN f.otd_eligible THEN i.freight_brl END AS comparable_freight_brl,
    i.product_weight_g
FROM flags AS f
LEFT JOIN olist_phase2.raw_customers AS c ON c.customer_id = f.customer_id
LEFT JOIN olist_phase2.order_item_summary AS i ON i.order_id = f.order_id
LEFT JOIN olist_phase2.raw_sellers AS s ON s.seller_id = i.sole_seller_id;

CREATE TABLE IF NOT EXISTS olist_phase2.order_fact (LIKE phase2_order_fact_build);
CREATE UNIQUE INDEX IF NOT EXISTS order_fact_order_id_key ON olist_phase2.order_fact (order_id);
TRUNCATE olist_phase2.order_fact;
INSERT INTO olist_phase2.order_fact SELECT * FROM phase2_order_fact_build;
ANALYZE olist_phase2.order_fact;

-- One historical order per sole known seller. Timestamps are still order-level.
CREATE OR REPLACE VIEW olist_phase2.seller_orders AS
SELECT order_id, sole_seller_id AS seller_id, seller_state, customer_state,
    purchase_date, purchase_month, order_status, order_count, item_count,
    duration_eligible_flag, otd_eligible_flag, on_time_flag, late_flag, late_days,
    split_eligible_flag, delivery_days, purchase_to_handoff_days, handoff_to_delivery_days,
    freight_brl, freight_comparable_flag, product_weight_g
FROM olist_phase2.order_fact
WHERE sole_seller_id IS NOT NULL;
