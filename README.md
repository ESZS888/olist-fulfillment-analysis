# Olist E-commerce Fulfillment Analysis

[简体中文](README.zh-CN.md)

This portfolio project uses anonymized Brazilian marketplace orders to identify **which delivery routes and sellers warrant an operational review**. It combines PostgreSQL for order-level modeling, Python for grouped diagnostics and seller scoring, Excel for reconciliation, and Power BI for reporting. The reporting window covers purchases from January 2017 through August 2018.

## Findings

| Decision | Evidence |
| --- | --- |
| Review the SP-to-RJ lane after carrier handoff | São Paulo (SP) and Rio de Janeiro (RJ) account for **50.71%** of late orders. For sole-seller orders starting in SP, median post-handoff time was **9.14 days** to RJ and **3.56 days** within SP. |
| Compare freight bands within route and weight groups | The highest and lowest freight bands had late rates of **7.98%** and **4.40%** overall. Among same-state orders weighing 1 to under 3 kg, the rates were **4.23%** and **5.14%**, respectively. |
| Prioritize sellers flagged under both sample thresholds | The 30-order threshold flagged **153 sellers**. The 50-order threshold flagged **104 sellers**. **97 sellers** appeared on both lists. |

## Dashboard preview

The static overview below uses reconciled results. The editable local Power BI report has three pages covering fulfillment, geography and freight, and seller risk.

![Olist fulfillment overview with KPIs and a monthly on-time delivery trend](powerbi/olist_overview_preview.png)

[Three-page layout preview (PDF)](powerbi/olist_layout_preview.pdf) · [Business report in Chinese (PDF)](reports/olist_fulfillment_business_report_zh.pdf)

## Data and license

The source is the **Brazilian E-Commerce Public Dataset by Olist**. Olist publishes the anonymized data under the **Creative Commons Attribution–NonCommercial–ShareAlike 4.0 International** license. This project aggregates and analyzes a selected historical window of the original data. [Olist on Kaggle](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) · [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)

## Reproduce the analysis

Use Windows PowerShell, Python 3.10 or later, and PostgreSQL 16 or later with `psql`. Use a local development database and a role that can create and own objects in the project schema. The Python analysis uses the standard library. Excel and Power BI Desktop are used to open the review artifacts.

1. Download the dataset from Kaggle and extract these five original CSVs into `data/raw/`: `olist_orders_dataset.csv`, `olist_order_items_dataset.csv`, `olist_customers_dataset.csv`, `olist_sellers_dataset.csv`, and `olist_products_dataset.csv`.
2. Configure your own PostgreSQL host, port, database, and role through `PGHOST`, `PGPORT`, `PGDATABASE`, and `PGUSER`. Keep the password in a local PostgreSQL password file. Set `PGPASSFILE` if you use a custom location.
3. Run the following commands from the project root. Pass `-Psql 'C:\path\to\psql.exe'` to the PowerShell script if `psql` is outside your PATH.

```powershell
python .\python\audit_raw.py .\data\raw
.\sql\run_phase2.ps1
python .\python\analyze_phase3.py
```

SQL writes the order-grain and sole-seller exports, KPI summaries, and reconciliation checks to `data/processed/`. Python reads those exports and writes the state, lane, freight, and seller analyses to the same directory. The core order totals and rates can be checked against the Excel review workbook in `reports/`.

## Repository contents

This portfolio edition contains the analysis code, [aggregate outputs](results/),
the PDF business report and static dashboard previews. Download the original data
from Olist to reproduce the analysis. The order-level Power BI and Excel files are
local deliverables.

To rebuild the dashboard, set the path in the Power Query source, import the
provided queries and add the supplied DAX measures. Use the following build guide
for field placement, relationships, and validation values.
[Power BI build guide](powerbi/01_三页实操指南.txt)

If you already have the local `olist_fulfillment(codex).pbix`, open it in Power BI Desktop to view the saved report. To refresh from a different project folder, update the `ProcessedFolder` value in the `FactOrder`, `FreightAll`, `FreightStrata`, and `SellerRisk` Power Query expressions. Month and customer-state selections synchronize across the first two pages. The freight and seller views use the fixed reporting window.

## KPI definitions and controls

| KPI | Definition |
| --- | --- |
| Order count | One row per order, including orders without item records and orders with canceled status. Item records are aggregated before the left join to orders. |
| On-time delivery (OTD) | Delivered orders with a valid actual timestamp on or after purchase and a valid estimated date on or after the purchase date. Delivery on or before the estimated calendar date counts as on time. Divide on-time orders by eligible orders. |
| Delivery P90 | The 90th percentile of elapsed days from purchase to customer delivery among delivered orders with valid timestamps. Both handoff segments use the same valid-timeline sample. |
| Freight | Recorded item freight charges summed to order grain in BRL. Comparisons use OTD-eligible orders with complete freight fields. Weight and route strata additionally require a known sole-seller route and positive recorded product weight. |
| Seller risk | Sole-seller orders only. The score combines the OTD percentile (70%) and reverse purchase-to-handoff P90 percentile (30%). Both samples must reach the chosen threshold. Scores at or below the cohort's 25th percentile enter the review list, which is prioritized by late-order volume. |

| Filter | Orders | OTD eligible | On time | Late | OTD |
| --- | ---: | ---: | ---: | ---: | ---: |
| All months and states | 99,092 | 96,203 | 89,672 | 6,531 | 93.21% |
| March 2018 | 7,211 | 7,003 | 5,675 | 1,328 | 81.04% |
| Customer state SP | 41,621 | 40,399 | 38,582 | 1,817 | 95.50% |

The dataset provides seller and customer states as route proxies. Carrier scans, service tiers, and carrier settlement costs are unavailable. Freight comparisons describe observed associations. Seller scores support historical triage. [Full metric definitions](docs/metric_definitions.txt)
