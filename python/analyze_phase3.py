"""Rebuild the Olist phase 3 analysis from the reconciled PostgreSQL exports."""

from __future__ import annotations

import argparse
import csv
import json
import math
from bisect import bisect_left, bisect_right
from collections import defaultdict
from dataclasses import dataclass
from decimal import Decimal
from fractions import Fraction
from pathlib import Path
from tempfile import TemporaryDirectory


WEIGHT_CUTS = (500, 1000, 3000)
WEIGHT_BANDS = ("lt_500g", "500_to_lt_1000g", "1000_to_lt_3000g", "ge_3000g")
ROUTE_TYPES = ("same_state", "cross_state")
MINIMUMS = (30, 50)


def read_csv(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        yield from csv.DictReader(stream)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def flag(row, name):
    value = row[name]
    require(value in ("0", "1"), f"{row['order_id']}: invalid {name}: {value!r}")
    return int(value)


def optional_number(text):
    if not text:
        return None
    number = Decimal(text)
    require(number.is_finite() and number >= 0, f"invalid nonnegative amount: {text!r}")
    return number


@dataclass(frozen=True, slots=True)
class Order:
    seller: str
    origin: str
    destination: str
    month: str
    eligible: int
    late: int
    late_days: int | None
    delivery: float | None
    handoff: float | None
    transit: float | None
    freight: Decimal | None
    weight: Decimal | None

    @property
    def route_type(self):
        if not (self.origin and self.destination):
            return None
        return "same_state" if self.origin == self.destination else "cross_state"


def read_orders(path, *, seller_export=False):
    orders = {}
    for row in read_csv(path):
        order_id = row["order_id"]
        require(order_id and order_id not in orders, f"duplicate or missing order ID in {path.name}: {order_id}")
        require(row["order_count"] == "1", f"{order_id}: expected one order per row")
        seller = row["seller_id" if seller_export else "sole_seller_id"]
        require(not seller_export or seller, f"{order_id}: seller export is missing a seller")
        if seller and not seller_export:
            require(row["item_count"] != "0" and row["known_seller_count"] == "1"
                    and row["unknown_seller_item_count"] == "0", f"{order_id}: invalid sole-seller attribution")
        require(not row["seller_state"] or seller, f"{order_id}: origin without a sole seller")
        month = row["purchase_month"]
        require("2017-01" <= month <= "2018-08", f"{order_id}: outside the reporting window")

        eligible = flag(row, "otd_eligible_flag")
        late = flag(row, "late_flag")
        require(late + flag(row, "on_time_flag") == eligible, f"{order_id}: OTD flags disagree")
        late_days = int(row["late_days"]) if row["late_days"] else None
        require((late_days is not None and late_days > 0) if late else late_days is None,
                f"{order_id}: late days disagree with its late flag")
        delivery, handoff, transit = (
            float(row[field]) if row[field] else None for field in
            ("delivery_days", "purchase_to_handoff_days", "handoff_to_delivery_days")
        )
        require(all(value is None or (math.isfinite(value) and value >= 0) for value in (delivery, handoff, transit)),
                f"{order_id}: invalid duration")
        require(flag(row, "duration_eligible_flag") == (delivery is not None),
                f"{order_id}: delivery eligibility disagrees with its duration")
        split = flag(row, "split_eligible_flag")
        require(split == (handoff is not None) == (transit is not None),
                f"{order_id}: handoff and transit must share a sample")
        if split:
            require(delivery is not None and math.isclose(delivery, handoff + transit, abs_tol=1e-9),
                    f"{order_id}: handoff and transit durations do not reconcile")

        freight_flag = flag(row, "freight_comparable_flag")
        freight = optional_number(row["freight_brl"]) if freight_flag else None
        require(not freight_flag or (eligible and freight is not None), f"{order_id}: invalid comparable freight")
        if not seller_export:
            require(freight == optional_number(row["comparable_freight_brl"]),
                    f"{order_id}: comparable freight disagrees with the flag")
        orders[order_id] = Order(seller, row["seller_state"], row["customer_state"], month,
                                 eligible, late, late_days, delivery, handoff, transit, freight,
                                 optional_number(row["product_weight_g"]))
    return orders


def percentile(sorted_values, percent):
    """Linear interpolation at zero-based position (n - 1) * p."""
    if not sorted_values:
        return None
    lower, remainder = divmod((len(sorted_values) - 1) * percent, 100)
    if not remainder:
        return sorted_values[lower]
    return (sorted_values[lower] * (100 - remainder) + sorted_values[lower + 1] * remainder) / 100


def ratio(numerator, denominator):
    return numerator / denominator if denominator else None


def group_by(orders, key):
    groups = defaultdict(list)
    for order in orders:
        groups[key(order)].append(order)
    return groups


def performance(orders):
    eligible = sum(order.eligible for order in orders)
    late = sum(order.late for order in orders)
    return {
        "order_count": len(orders), "otd_eligible_orders": eligible,
        "otd_excluded_orders": len(orders) - eligible,
        "on_time_orders": eligible - late, "late_orders": late,
        "on_time_rate": ratio(eligible - late, eligible), "late_rate": ratio(late, eligible),
    }


def durations(orders, attribute, prefix):
    values = sorted(value for order in orders if (value := getattr(order, attribute)) is not None)
    return {
        f"{prefix}_p50_days": percentile(values, 50),
        f"{prefix}_p90_days": percentile(values, 90),
    }


def states(orders, total):
    rows = []
    for state, sample in group_by(orders, lambda order: order.destination or "unknown").items():
        result = performance(sample)
        late_rate = result["late_rate"]
        rows.append({
            "customer_state": state, **result,
            "share_of_platform_late_orders": ratio(result["late_orders"], total["late_orders"]),
            "late_rate_vs_platform_pp": (late_rate - total["late_rate"]) * 100
                if late_rate is not None and total["late_rate"] is not None else None,
            "delivery_eligible_orders": sum(order.delivery is not None for order in sample),
            **durations(sample, "delivery", "delivery"),
            **durations(sample, "late_days", "late"),
        })
    return sorted(rows, key=lambda row: (-row["late_orders"], row["customer_state"]))


def lane_metrics(sample):
    return {
        **performance(sample),
        "split_eligible_orders": sum(order.handoff is not None for order in sample),
        "split_excluded_deliveries": sum(order.delivery is not None and order.handoff is None for order in sample),
        **durations(sample, "handoff", "purchase_to_handoff"),
        **durations(sample, "transit", "handoff_to_delivery"),
    }


def lanes(known_routes):
    return sorted((
        {"seller_state": origin, "customer_state": dest, "route_type": sample[0].route_type,
         **lane_metrics(sample)}
        for (origin, dest), sample in group_by(known_routes, lambda order: (order.origin, order.destination)).items()
    ), key=lambda row: (-row["split_eligible_orders"], row["seller_state"], row["customer_state"]))


def freight_groups(orders, cuts):
    buckets = [[] for _ in range(len(cuts) + 1)]
    for order in orders:
        buckets[bisect_left(cuts, order.freight)].append(order)
    return [{
        "freight_band": f"Q{index + 1}",
        "lower_brl_exclusive": cuts[index - 1] if index else None,
        "upper_brl_inclusive": cuts[index] if index < len(cuts) else None,
        "compared_orders": len(sample),
        "on_time_orders": len(sample) - (late := sum(order.late for order in sample)),
        "late_orders": late, "late_rate": ratio(late, len(sample)),
        "avg_freight_brl": sum(order.freight for order in sample) / len(sample) if sample else None,
    } for index, sample in enumerate(buckets)]


def freight_analysis(comparable):
    amounts = sorted(order.freight for order in comparable)
    require(amounts, "no freight-comparable orders")
    cuts = [percentile(amounts, p) for p in (25, 50, 75)]
    with_route = [order for order in comparable if order.route_type]
    restricted = [order for order in with_route if order.weight is not None and order.weight > 0]
    strata = group_by(restricted, lambda order: (order.route_type, bisect_right(WEIGHT_CUTS, order.weight)))
    rows = [
        {"route_type": route, "weight_band": band,
         "weight_lower_g_inclusive": WEIGHT_CUTS[index - 1] if index else None,
         "weight_upper_g_exclusive": WEIGHT_CUTS[index] if index < len(WEIGHT_CUTS) else None,
         **result}
        for route in ROUTE_TYPES
        for index, band in enumerate(WEIGHT_BANDS)
        for result in freight_groups(strata.get((route, index), []), cuts)
    ]
    coverage = {
        "freight_comparable_orders": len(comparable),
        "stratified_orders": len(restricted),
        "freight_excluded_no_single_seller_route": len(comparable) - len(with_route),
        "freight_excluded_missing_or_nonpositive_weight_after_route_check": len(with_route) - len(restricted),
        "freight_cutpoints_brl": cuts,
        "freight_stratified_late_orders": sum(order.late for order in restricted),
    }
    return freight_groups(comparable, cuts), rows, coverage


def tied_percentiles(values, *, higher_is_better):
    ranked = sorted(values.items(), key=lambda item: item[1], reverse=not higher_is_better)
    if len(ranked) < 2:
        return {key: Fraction(1, 2) for key, _ in ranked}
    ranks = {}
    first = 0
    while first < len(ranked):
        end = first + 1
        while end < len(ranked) and ranked[end][1] == ranked[first][1]:
            end += 1
        score = Fraction(first + end - 1, 2 * (len(ranked) - 1))
        for index in range(first, end):
            ranks[ranked[index][0]] = score
        first = end
    return ranks


def seller_metrics(orders):
    return {
        seller: {
            "seller_id": seller, "seller_state": sample[0].origin,
            **performance(sample),
            "split_eligible_orders": sum(order.handoff is not None for order in sample),
            **durations(sample, "handoff", "purchase_to_handoff"),
        }
        for seller, sample in group_by(orders, lambda order: order.seller).items()
    }


def assign_scores(sellers, minimum):
    eligible = {key: row for key, row in sellers.items()
                if min(row["otd_eligible_orders"], row["split_eligible_orders"]) >= minimum}
    otd = tied_percentiles({key: Fraction(row["on_time_orders"], row["otd_eligible_orders"])
                           for key, row in eligible.items()}, higher_is_better=True)
    handoff = tied_percentiles({key: row["purchase_to_handoff_p90_days"] for key, row in eligible.items()},
                               higher_is_better=False)
    scores = {key: 70 * otd[key] + 30 * handoff[key] for key in eligible}
    threshold = percentile(sorted(scores.values()), 25)
    candidates = {key for key, score in scores.items() if score <= threshold}
    follow_up = {
        key: rank for rank, key in enumerate(
            sorted(candidates, key=lambda key: (-eligible[key]["late_orders"], scores[key], key)), start=1
        )
    }
    suffix = f"_{minimum}"
    for key, row in sellers.items():
        row.update({
            "otd_percentile" + suffix: 100 * otd[key] if key in eligible else None,
            "handoff_reverse_percentile" + suffix: 100 * handoff[key] if key in eligible else None,
            "otd_points" + suffix: 70 * otd[key] if key in eligible else None,
            "handoff_points" + suffix: 30 * handoff[key] if key in eligible else None,
            "score" + suffix: scores.get(key),
            "status" + suffix: ("follow_up" if key in candidates else "scored")
                if key in eligible else "insufficient_sample",
            "risk_rank" + suffix: follow_up.get(key),
        })
    return eligible, follow_up, threshold


def seller_analysis(orders):
    sellers = seller_metrics(orders)
    cohort_30, risk_30, cutoff_30 = assign_scores(sellers, MINIMUMS[0])
    cohort_50, risk_50, cutoff_50 = assign_scores(sellers, MINIMUMS[1])
    labels = {
        (True, True): "both", (False, True): "50_only",
    }
    sensitivity = []
    for key in risk_30.keys() | risk_50.keys():
        row = sellers[key]
        change = labels.get((key in risk_30, key in risk_50))
        if not change:
            change = "30_only_still_eligible" if key in cohort_50 else "30_only_below_50"
        sensitivity.append({"risk_change": change, **row})
    sensitivity.sort(key=lambda row: (row["risk_rank_30"] is None, row["risk_rank_30"] or row["risk_rank_50"]))
    result = {
        "sellers_with_sole_seller_orders": len(sellers),
        "scored_sellers_30": len(cohort_30), "scored_sellers_50": len(cohort_50),
        "risk_sellers_30": len(risk_30), "risk_sellers_50": len(risk_50),
        "risk_late_orders_30": sum(sellers[key]["late_orders"] for key in risk_30),
        "risk_late_orders_50": sum(sellers[key]["late_orders"] for key in risk_50),
        "score_cutoff_30": cutoff_30, "score_cutoff_50": cutoff_50,
        "risk_sellers_both": len(risk_30.keys() & risk_50.keys()),
        "risk_30_only_below_50": sum(row["risk_change"] == "30_only_below_50" for row in sensitivity),
        "risk_30_only_still_eligible": sum(row["risk_change"] == "30_only_still_eligible" for row in sensitivity),
        "risk_50_only": sum(row["risk_change"] == "50_only" for row in sensitivity),
    }
    scorecard = sorted(sellers.values(), key=lambda row: (
        row["score_30"] is None, -(row["score_30"] or 0), row["seller_id"]
    ))
    return scorecard, sensitivity, result


def verify_kpi(orders, seller_orders, source):
    require({key: order for key, order in orders.items() if order.seller} == seller_orders,
            "seller_orders does not match the sole-seller subset of order_fact")
    observed = performance(list(orders.values()))
    expected, = read_csv(source / "kpi_overall.csv")
    for name in ("order_count", "otd_eligible_orders", "on_time_orders", "late_orders"):
        require(observed[name] == int(expected[name]), f"Phase 2 overall mismatch: {name}")
    comparable = [order for order in orders.values() if order.freight is not None]
    require(len(comparable) == int(expected["freight_comparable_orders"])
            and sum(order.freight for order in comparable) == Decimal(expected["freight_total_brl"]),
            "Phase 2 freight totals do not reconcile")
    return observed, comparable


def write_csv(path, rows):
    def format_value(value):
        if isinstance(value, Fraction):
            return f"{float(value):.10f}"
        if isinstance(value, Decimal):
            return format(value, "f")
        if isinstance(value, float):
            return f"{value:.10f}"
        return value

    with path.open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows({key: format_value(value) for key, value in row.items()} for row in rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project-root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--output-dir", type=Path, help="Defaults to the project's data/processed directory")
    args = parser.parse_args()
    source = args.project_root / "data" / "processed"
    output = args.output_dir or source

    orders = read_orders(source / "order_fact.csv")
    seller_orders = read_orders(source / "seller_orders.csv", seller_export=True)
    overall, comparable = verify_kpi(orders, seller_orders, source)
    customers = states(orders.values(), overall)
    known_routes = [order for order in seller_orders.values() if order.route_type]
    lane_rows = lanes(known_routes)
    bands, strata, coverage = freight_analysis(comparable)
    scorecard, sensitivity, seller_stats = seller_analysis(seller_orders.values())
    summary = {
        "purchase_month_window": ["2017-01", "2018-08"],
        **overall,
        "single_seller_orders": len(seller_orders),
        "single_seller_late_orders": sum(order.late for order in seller_orders.values()),
        "known_route_orders": len(known_routes),
        "route_rollups": {route: lane_metrics([order for order in known_routes if order.route_type == route])
                          for route in ROUTE_TYPES},
        "freight": {
            "non_otd_eligible_orders": overall["otd_excluded_orders"],
            "otd_eligible_orders_excluded_from_freight": overall["otd_eligible_orders"] - len(comparable),
            **coverage,
        },
        "seller": seller_stats,
    }
    require(sum(row["late_orders"] for row in customers) == overall["late_orders"], "state late counts do not reconcile")
    require(sum(row["order_count"] for row in lane_rows) == len(known_routes), "lane order counts do not reconcile")
    require(sum(row["compared_orders"] for row in bands) == len(comparable), "freight bands do not reconcile")
    require(sum(row["compared_orders"] for row in strata) == coverage["stratified_orders"],
            "freight strata do not reconcile")
    tables = {
        "customer_state_delay.csv": customers,
        "single_seller_lanes.csv": lane_rows,
        "freight_bands.csv": bands,
        "freight_stratified.csv": strata,
        "seller_scorecard.csv": scorecard,
        "seller_risk_sensitivity.csv": sensitivity,
    }
    output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix=".phase3-", dir=output) as stage:
        stage = Path(stage)
        for name, rows in tables.items():
            require(rows, f"no records for {name}")
            write_csv(stage / name, rows)
        (stage / "phase3_summary.json").write_text(
            json.dumps(summary, indent=2, ensure_ascii=False, default=float) + "\n", encoding="utf-8"
        )
        for name in (*tables, "phase3_summary.json"):
            (stage / name).replace(output / name)
    print(f"Reconciled {len(orders):,} orders and {len(seller_orders):,} sole-seller orders. Wrote {len(tables) + 1} files.")


if __name__ == "__main__":
    main()
