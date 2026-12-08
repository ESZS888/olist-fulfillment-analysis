-- Compute percentiles on order rows within each group and rates from counts.
CREATE OR REPLACE VIEW olist_phase2.fulfillment_kpi AS
SELECT
    CASE WHEN grouping(purchase_month) = 0 THEN 'month'
         WHEN grouping(customer_state) = 0 THEN 'state'
         ELSE 'overall' END AS scope,
    purchase_month, customer_state,
    count(*) AS order_count,
    sum(duration_eligible_flag) AS duration_eligible_orders,
    count(*) - sum(duration_eligible_flag) AS duration_excluded_orders,
    sum(otd_eligible_flag) AS otd_eligible_orders,
    count(*) - sum(otd_eligible_flag) AS otd_excluded_orders,
    sum(on_time_flag) AS on_time_orders,
    sum(late_flag) AS late_orders,
    sum(on_time_flag)::numeric / nullif(sum(otd_eligible_flag), 0) AS on_time_rate,
    sum(late_flag)::numeric / nullif(sum(otd_eligible_flag), 0) AS late_rate,
    sum(canceled_flag) AS canceled_orders,
    sum(canceled_flag)::numeric / nullif(count(*), 0) AS canceled_rate,
    sum(split_eligible_flag) AS split_eligible_orders,
    sum(duration_eligible_flag) - sum(split_eligible_flag) AS split_excluded_deliveries,
    percentile_cont(0.5) WITHIN GROUP (ORDER BY delivery_days) AS delivery_p50_days,
    percentile_cont(0.9) WITHIN GROUP (ORDER BY delivery_days) AS delivery_p90_days,
    percentile_cont(0.9) WITHIN GROUP (ORDER BY purchase_to_handoff_days) AS purchase_to_handoff_p90_days,
    percentile_cont(0.9) WITHIN GROUP (ORDER BY handoff_to_delivery_days) AS handoff_to_delivery_p90_days,
    sum(freight_comparable_flag) AS freight_comparable_orders,
    sum(otd_eligible_flag) - sum(freight_comparable_flag) AS freight_excluded_otd_orders,
    sum(comparable_freight_brl) AS freight_total_brl,
    avg(comparable_freight_brl) AS freight_per_order_brl
FROM olist_phase2.order_fact
GROUP BY GROUPING SETS ((), (purchase_month), (customer_state));
