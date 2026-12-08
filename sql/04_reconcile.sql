-- Benchmarks from the Phase 1 audit of the original Olist snapshot.
CREATE OR REPLACE VIEW olist_phase2.phase2_reconciliation AS
WITH checks (scope, metric, expected, actual) AS (
    SELECT 'raw', 'orders', 99441, count(*) FROM olist_phase2.raw_orders
    UNION ALL SELECT 'raw', 'order_items', 112650, count(*) FROM olist_phase2.raw_order_items
    UNION ALL SELECT 'raw', 'customers', 99441, count(*) FROM olist_phase2.raw_customers
    UNION ALL SELECT 'raw', 'sellers', 3095, count(*) FROM olist_phase2.raw_sellers
    UNION ALL SELECT 'raw', 'products', 32951, count(*) FROM olist_phase2.raw_products
    UNION ALL SELECT 'raw', 'orders_without_items', 775, count(*)
        FROM olist_phase2.raw_orders AS o
        WHERE NOT EXISTS (SELECT FROM olist_phase2.raw_order_items AS i WHERE i.order_id = o.order_id)
    UNION ALL SELECT 'raw', 'orders_with_multiple_known_sellers', 1278, count(*)
        FROM olist_phase2.order_item_summary WHERE known_seller_count > 1
    UNION ALL SELECT 'raw', 'item_freight_cents', 225190954,
        (sum(olist_phase2.nonnegative_number(freight_value)) * 100)::bigint
        FROM olist_phase2.raw_order_items
    UNION ALL
    SELECT 'overall', c.metric, c.expected, c.actual
    FROM (
        SELECT count(*) AS orders, count(DISTINCT order_id) AS unique_ids,
            sum(otd_eligible_flag) AS eligible, sum(on_time_flag) AS on_time,
            sum(late_flag) AS late, sum(split_eligible_flag) AS split
        FROM olist_phase2.order_fact
    ) AS m
    CROSS JOIN LATERAL (VALUES ('order_count', 99092, m.orders), ('unique_order_ids', 99092, m.unique_ids),
        ('otd_eligible_orders', 96203, m.eligible), ('on_time_orders', 89672, m.on_time),
        ('late_orders', 6531, m.late), ('split_eligible_orders', 96018, m.split)) AS c(metric, expected, actual)
    UNION ALL SELECT 'overall', 'seller_orders_duplicate_ids', 0, count(*) - count(DISTINCT order_id)
        FROM olist_phase2.seller_orders
    UNION ALL
    SELECT '2018-03', c.metric, c.expected, c.actual
    FROM (
        SELECT count(*) AS orders, sum(otd_eligible_flag) AS eligible,
            sum(on_time_flag) AS on_time, sum(late_flag) AS late
        FROM olist_phase2.order_fact WHERE purchase_month = '2018-03'
    ) AS m
    CROSS JOIN LATERAL (VALUES ('order_count', 7211, m.orders), ('otd_eligible_orders', 7003, m.eligible),
        ('on_time_orders', 5675, m.on_time), ('late_orders', 1328, m.late)) AS c(metric, expected, actual)
)
SELECT scope, metric, expected, actual, coalesce(expected = actual, false) AS passed
FROM checks;

CREATE OR REPLACE VIEW olist_phase2.phase2_spot_checks AS
WITH sampled (sort_key, order_id) AS (
    VALUES (1, '5342acb7b183acec77f59e4d78f7c804'),
           (2, 'b3e86749e6dd7b4df4f345abbd329912'),
           (3, '0e6dbbc7484dc1ee0392c9ca801035c2')
)
SELECT s.sort_key, s.order_id, f.order_status,
    f.purchase_at, f.delivered_at, f.estimated_delivery_date,
    f.item_count, f.known_seller_count, f.otd_eligible_flag, f.on_time_flag, f.late_flag,
    f.late_days, f.canceled_flag, f.freight_brl, f.freight_comparable_flag,
    (f.sole_seller_id IS NOT NULL)::integer AS in_seller_orders_flag,
    d.item_freight_values
FROM sampled AS s
LEFT JOIN olist_phase2.order_fact AS f ON f.order_id = s.order_id
LEFT JOIN LATERAL (
    SELECT string_agg(i.freight_value, ' + ' ORDER BY i.order_item_id) AS item_freight_values
    FROM olist_phase2.raw_order_items AS i WHERE i.order_id = s.order_id
) AS d ON true;

DO $$
DECLARE
    failing text;
BEGIN
    SELECT string_agg(scope || '.' || metric, ', ' ORDER BY scope, metric)
    INTO failing FROM olist_phase2.phase2_reconciliation WHERE NOT passed;
    IF failing IS NOT NULL THEN
        RAISE EXCEPTION 'Phase 1 benchmarks do not match: %', failing;
    END IF;
    IF EXISTS (
        SELECT FROM olist_phase2.order_fact
        WHERE on_time_flag + late_flag <> otd_eligible_flag
           OR (sole_seller_id IS NOT NULL AND (known_seller_count <> 1 OR unknown_seller_item_count <> 0))
           OR (split_eligible_flag = 1 AND duration_eligible_flag = 0)
    ) THEN
        RAISE EXCEPTION 'Invalid eligibility or seller attribution in order_fact';
    END IF;
    IF (
        SELECT count(*) FROM olist_phase2.phase2_spot_checks
        WHERE (sort_key = 1 AND otd_eligible_flag = 1 AND on_time_flag = 1
                AND in_seller_orders_flag = 1 AND freight_brl = 38.21)
           OR (sort_key = 2 AND otd_eligible_flag = 1 AND late_flag = 1 AND late_days = 3
                AND known_seller_count = 2 AND in_seller_orders_flag = 0 AND freight_brl = 93.65)
           OR (sort_key = 3 AND order_status = 'canceled' AND canceled_flag = 1
                AND otd_eligible_flag = 0 AND item_count = 0 AND in_seller_orders_flag = 0
                AND freight_brl IS NULL)
    ) <> 3 THEN
        RAISE EXCEPTION 'One or more sample orders failed the expected result';
    END IF;
END
$$;
