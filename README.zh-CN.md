# Olist 电商物流履约分析

[English version](README.md)

这个个人项目使用巴西电商平台的匿名订单，帮助运营团队判断**哪些线路和商家应该优先排查**。项目用 PostgreSQL 建立订单级数据表，用 Python 分析地区、线路和商家表现，用 Excel 对账，并通过 Power BI 展示结果。分析窗口为 **2017 年 1 月至 2018 年 8 月**，按下单日期统计。

## 主要发现

| 运营行动 | 数据证据 |
| --- | --- |
| 优先核查 SP 至 RJ 线路的交运后环节 | 圣保罗州（SP）和里约热内卢州（RJ）合计占平台延迟订单的 **50.71%**。在同样从 SP 出发的单商家订单中，送往 RJ 的交运后耗时中位数为 **9.14 天**，SP 州内为 **3.56 天**。 |
| 按线路和重量分组复核运费与延迟 | 全体可比订单中，最高和最低运费组的延迟率分别为 **7.98%** 和 **4.40%**。在同州、商品重量 1 至小于 3 kg 的订单中，两组分别为 **4.23%** 和 **5.14%**，关系方向发生变化。 |
| 优先跟进两套样本门槛均命中的商家 | 30 单门槛下有 **153 家**商家入选风险清单，50 单门槛下有 **104 家**入选，两套名单共有 **97 家**商家。 |

## 看板预览

下图是根据已对账数据制作的静态总览。本地可编辑的 Power BI 报表包含「履约总览」「地区与运费」「商家风险」三页。

![Olist 履约总览，展示订单量、准时率和月度趋势](powerbi/olist_overview_preview.png)

[三页版式预览（PDF）](powerbi/olist_layout_preview.pdf) · [中文业务报告（PDF）](reports/olist_fulfillment_business_report_zh.pdf)

## 数据来源与许可

数据来自 Olist 发布的 **Brazilian E-Commerce Public Dataset by Olist**。原始数据已匿名化，采用 **知识共享署名-非商业性使用-相同方式共享 4.0 国际许可（CC BY-NC-SA 4.0）**。本项目选取原始数据中的一段历史窗口进行汇总和分析。[Kaggle 数据页](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) · [许可说明](https://creativecommons.org/licenses/by-nc-sa/4.0/deed.zh-hans)

## 复跑步骤

使用 Windows PowerShell、Python 3.10 或更新版本，以及 PostgreSQL 16 或更新版本和客户端 `psql`。准备一个本地开发数据库。连接角色需要拥有创建项目 schema 和对象的权限。Python 脚本使用标准库。Excel 和 Power BI Desktop 用于查看交付文件。

1. 从 Kaggle 下载数据，将以下五个原始 CSV 解压到 `data/raw/`。文件包括 `olist_orders_dataset.csv`、`olist_order_items_dataset.csv`、`olist_customers_dataset.csv`、`olist_sellers_dataset.csv` 和 `olist_products_dataset.csv`。
2. 用 `PGHOST`、`PGPORT`、`PGDATABASE` 和 `PGUSER` 设置自己的 PostgreSQL 主机、端口、数据库和角色。将密码存放在本地 PostgreSQL 密码文件中。使用自定义密码文件位置时，设置 `PGPASSFILE`。
3. 在项目根目录按顺序运行以下命令。如果 `psql` 不在 PATH 中，给 PowerShell 脚本传入 `-Psql 'C:\path\to\psql.exe'`。

```powershell
python .\python\audit_raw.py .\data\raw
.\sql\run_phase2.ps1
python .\python\analyze_phase3.py
```

SQL 把订单级表、单商家订单表、KPI 汇总和对账结果写入 `data/processed/`。Python 基于这些导出计算客户州、线路、运费和商家分析，结果写回同一目录。用 `reports/` 中的 `fulfillment_review.xlsx` 复核核心单量和比例。

## 仓库内容

仓库包含分析代码、[聚合结果](results/)、业务报告和看板静态预览。请从 Olist 数据页获取原始数据复跑，包含订单明细的 Power BI 和 Excel 文件保存在本地。

可以用仓库中的 Power Query 查询、DAX 和实操指南重新制作看板。先把查询中的 CSV 目录改为本机路径，再导入各张表。[Power BI 实操指南](powerbi/01_三页实操指南.txt)

如果你已有 `powerbi/` 下的 `olist_fulfillment(codex).pbix`，可在 Power BI Desktop 中打开。换项目目录后如需刷新，更新 `FactOrder`、`FreightAll`、`FreightStrata` 和 `SellerRisk` 的 Power Query 表达式中的 `ProcessedFolder`。月份与客户州筛选在前两页同步，运费与商家分析使用固定历史窗口。

## KPI 口径与验收值

| 指标 | 口径 |
| --- | --- |
| 总订单量 | 每笔订单一行，包含取消订单和无商品明细的订单。先聚合商品明细，再与订单表左连接。 |
| 准时送达率（OTD） | 纳入状态为已送达、下单和签收时间有效且签收不早于下单的订单。预计送达日期也须有效，且不早于下单日期。按日历日期比较，当天或提前签收计为准时。准时率等于准时订单数除以符合条件的订单数。 |
| 履约 P90 | 在签收时间有效的已送达订单中，计算从下单到签收的实际天数的第 90 百分位数。交运前与交运后耗时使用同一批时间顺序有效的订单。 |
| 订单运费 | 将商品明细中的记录运费加总到订单级，单位为 BRL。运费比较仅纳入可判断准时性且运费完整的订单。线路和重量分层另需已知的单商家线路及正值商品重量。 |
| 商家风险 | 使用单商家订单。评分为准时率同群百分位乘以 70%，加上交运前 P90 的反向百分位乘以 30%。准时率和耗时拆分的有效样本均须达到所选门槛。得分在同群第 25 百分位及以下的商家进入风险清单，再按延迟单量排序。 |

| 筛选范围 | 总订单 | OTD 有效单量 | 准时 | 延迟 | 准时率 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 全部月份和州 | 99,092 | 96,203 | 89,672 | 6,531 | 93.21% |
| 仅 2018 年 3 月 | 7,211 | 7,003 | 5,675 | 1,328 | 81.04% |
| 仅客户州 SP | 41,621 | 40,399 | 38,582 | 1,817 | 95.50% |

项目以商家州和客户州近似表示物流线路。数据缺少承运商扫描、服务档位和承运商结算成本。运费比较反映历史样本中的观察关联，商家评分用于安排核查顺序。[中英对照 KPI 字典](docs/olist-kpi-zh-en.txt)
