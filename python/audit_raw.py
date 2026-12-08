from __future__ import annotations

import argparse
import csv
from collections import Counter, defaultdict
from datetime import datetime
from decimal import Decimal, InvalidOperation
from pathlib import Path


SPECS = {
    "orders": (
        ("order_id",),
        (
            "customer_id",
            "order_status",
            "order_purchase_timestamp",
            "order_approved_at",
            "order_delivered_carrier_date",
            "order_delivered_customer_date",
            "order_estimated_delivery_date",
        ),
    ),
    "order_items": (
        ("order_id", "order_item_id"),
        ("seller_id", "product_id", "shipping_limit_date", "price", "freight_value"),
    ),
    "customers": (("customer_id",), ("customer_state",)),
    "sellers": (("seller_id",), ("seller_state",)),
    "products": (("product_id",), ("product_weight_g",)),
}


def read_table(raw_dir, name, key_fields, extra_fields):
    path = raw_dir / f"olist_{name}_dataset.csv"
    fields = key_fields + extra_fields
    with path.open(encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source)
        missing = set(fields) - set(reader.fieldnames or ())
        if missing:
            raise ValueError(f"{path.name}: missing columns {', '.join(sorted(missing))}")
        rows = [
            {field: (row[field] or "").strip() for field in fields}
            for row in reader
        ]

    keys = Counter(tuple(row[field] for field in key_fields) for row in rows)
    duplicate_rows = sum(count - 1 for count in keys.values())
    blank_keys = sum(count for key, count in keys.items() if not all(key))
    blanks = {field: sum(not row[field] for row in rows) for field in fields}
    print(f"{name}: rows={len(rows):,}, duplicate_extra_rows={duplicate_rows:,}, blank_keys={blank_keys:,}")
    print("  blank fields:", ", ".join(f"{field}={count:,}" for field, count in blanks.items()))
    return rows


def check_links(tables):
    links = (
        ("orders", "customers", "customer_id"),
        ("order_items", "orders", "order_id"),
        ("order_items", "sellers", "seller_id"),
        ("order_items", "products", "product_id"),
    )
    for source, target, field in links:
        target_keys = {row[field] for row in tables[target] if row[field]}
        missing = sum(row[field] not in target_keys for row in tables[source])
        print(f"{source}.{field} absent in {target}: {missing:,}")

    sellers_by_order = defaultdict(set)
    for row in tables["order_items"]:
        sellers_by_order[row["order_id"]].add(row["seller_id"])
    order_ids = {row["order_id"] for row in tables["orders"] if row["order_id"]}
    no_items = sum(order not in sellers_by_order for order in order_ids)
    unknown_seller = sum("" in sellers_by_order.get(order, ()) for order in order_ids)
    multi_seller = sum(
        len(sellers_by_order.get(order, set()) - {""}) > 1 for order in order_ids
    )
    print(f"Orders with no item rows: {no_items:,}")
    print(f"Orders with at least one blank seller ID: {unknown_seller:,}")
    print(f"Orders with multiple known sellers: {multi_seller:,}")


def audit_freight(items):
    blank_amounts = 0
    invalid_amounts = 0
    valid_total = Decimal(0)
    for row in items:
        raw_amount = row["freight_value"]
        if not raw_amount:
            blank_amounts += 1
            continue
        try:
            amount = Decimal(raw_amount)
        except InvalidOperation:
            invalid_amounts += 1
            continue
        if amount.is_finite() and amount >= 0:
            valid_total += amount
        else:
            invalid_amounts += 1
    print(f"Item freight: blank={blank_amounts:,}, invalid={invalid_amounts:,}, valid sum={valid_total:,.2f} BRL")


def parse_stamp(row, field, invalid_dates):
    value = row[field]
    if value:
        try:
            return datetime.strptime(value, "%Y-%m-%d %H:%M:%S")
        except ValueError:
            invalid_dates[field] += 1
    return None


def audit_timeline(orders):
    invalid_dates = Counter()
    status_counts = Counter()
    totals = Counter()
    by_month = defaultdict(Counter)
    purchase_min = None
    purchase_max = None

    for row in orders:
        status = row["order_status"] or "(blank)"
        status_counts[status] += 1
        purchase = parse_stamp(row, "order_purchase_timestamp", invalid_dates)
        actual = parse_stamp(row, "order_delivered_customer_date", invalid_dates)
        estimate = parse_stamp(row, "order_estimated_delivery_date", invalid_dates)
        handover = parse_stamp(row, "order_delivered_carrier_date", invalid_dates)
        parse_stamp(row, "order_approved_at", invalid_dates)

        if purchase:
            purchase_min = min(purchase_min, purchase) if purchase_min else purchase
            purchase_max = max(purchase_max, purchase) if purchase_max else purchase
        month = by_month[purchase.strftime("%Y-%m") if purchase else "(unknown)"]
        month["orders"] += 1
        month["delivered_status"] += status == "delivered"
        month["canceled_status"] += status == "canceled"
        if purchase and actual and actual < purchase:
            totals["actual_before_purchase"] += 1
        if purchase and estimate and estimate.date() < purchase.date():
            totals["eta_before_purchase_date"] += 1
        if status != "delivered":
            totals["non_delivered_status_with_actual"] += actual is not None
            continue

        totals["delivered_status_without_valid_actual"] += actual is None
        if not (purchase and actual and actual >= purchase):
            continue

        month["duration_eligible"] += 1
        totals["valid_delivery_without_valid_handover"] += not (
            handover and purchase <= handover <= actual
        )
        if handover and purchase <= handover <= actual:
            month["split_eligible"] += 1
        if estimate and estimate.date() >= purchase.date():
            month["sla_eligible"] += 1
            month["on_time"] += actual.date() <= estimate.date()

    print("Order statuses:", ", ".join(f"{status}={count:,}" for status, count in status_counts.most_common()))
    print(f"Purchase range: {purchase_min} through {purchase_max}")
    print("Unparseable nonblank order timestamps:", dict(invalid_dates))
    print("Timeline exceptions:", dict(totals))
    print("Purchase month, orders, delivered status, canceled, duration eligible, split eligible, SLA eligible, on time")
    for month, counts in sorted(by_month.items()):
        print(
            f"{month}, {counts['orders']}, {counts['delivered_status']}, {counts['canceled_status']}, "
            f"{counts['duration_eligible']}, {counts['split_eligible']}, {counts['sla_eligible']}, {counts['on_time']}"
        )


def main():
    parser = argparse.ArgumentParser(description="Audit the five Olist CSV files used by this project.")
    parser.add_argument("raw_dir", type=Path, help="Directory with the extracted Olist CSV files")
    args = parser.parse_args()

    try:
        tables = {
            name: read_table(args.raw_dir, name, *spec)
            for name, spec in SPECS.items()
        }
    except (OSError, ValueError, csv.Error) as error:
        parser.exit(1, f"Audit failed: {error}\n")

    check_links(tables)
    audit_freight(tables["order_items"])
    audit_timeline(tables["orders"])


if __name__ == "__main__":
    main()
