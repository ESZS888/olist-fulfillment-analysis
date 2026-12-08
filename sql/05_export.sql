-- run_phase2.ps1 publishes these files after psql exits successfully.
\copy (SELECT * FROM olist_phase2.order_fact ORDER BY order_id) TO '.phase2-export/order_fact.csv' WITH (FORMAT csv, HEADER, ENCODING 'UTF8')
\copy (SELECT * FROM olist_phase2.seller_orders ORDER BY seller_id, order_id) TO '.phase2-export/seller_orders.csv' WITH (FORMAT csv, HEADER, ENCODING 'UTF8')
\copy (SELECT * FROM olist_phase2.fulfillment_kpi WHERE scope = 'overall') TO '.phase2-export/kpi_overall.csv' WITH (FORMAT csv, HEADER, ENCODING 'UTF8')
\copy (SELECT * FROM olist_phase2.fulfillment_kpi WHERE scope = 'month' ORDER BY purchase_month) TO '.phase2-export/kpi_month.csv' WITH (FORMAT csv, HEADER, ENCODING 'UTF8')
\copy (SELECT * FROM olist_phase2.fulfillment_kpi WHERE scope = 'state' ORDER BY late_orders DESC, customer_state) TO '.phase2-export/kpi_state.csv' WITH (FORMAT csv, HEADER, ENCODING 'UTF8')
\copy (SELECT * FROM olist_phase2.phase2_reconciliation ORDER BY scope, metric) TO '.phase2-export/reconciliation.csv' WITH (FORMAT csv, HEADER, ENCODING 'UTF8')
\copy (SELECT * FROM olist_phase2.phase2_spot_checks ORDER BY sort_key) TO '.phase2-export/spot_checks.csv' WITH (FORMAT csv, HEADER, ENCODING 'UTF8')
