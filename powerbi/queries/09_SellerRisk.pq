let
    BaseColumns = {"seller_id", "seller_state", "order_count", "otd_eligible_orders", "split_eligible_orders",
                   "on_time_rate", "late_orders", "purchase_to_handoff_p90_days"},
    ThresholdFields = {"status", "risk_rank", "score", "otd_points", "handoff_points"},
    Source = ReadOlistCsv("seller_scorecard.csv", {
        {"seller_id", type text}, {"seller_state", type text}, {"order_count", Int64.Type},
        {"otd_eligible_orders", Int64.Type}, {"split_eligible_orders", Int64.Type},
        {"on_time_rate", type number}, {"late_orders", Int64.Type},
        {"purchase_to_handoff_p90_days", type number},
        {"status_30", type text}, {"risk_rank_30", Int64.Type}, {"score_30", type number},
        {"otd_points_30", type number}, {"handoff_points_30", type number},
        {"status_50", type text}, {"risk_rank_50", Int64.Type}, {"score_50", type number},
        {"otd_points_50", type number}, {"handoff_points_50", type number}
    }),
    Both = Table.AddColumn(Source, "risk_both", each
        if [status_30] = "follow_up" and [status_50] = "follow_up" then 1 else 0, Int64.Type),
    ShortID = Table.AddColumn(Both, "seller_short", each Text.Start([seller_id], 8), type text),
    ForThreshold = (minimum as number) as table =>
        let
            Names = List.Transform(ThresholdFields, each _ & "_" & Number.ToText(minimum, "0", "en-US")),
            Selected = Table.SelectColumns(ShortID, BaseColumns & {"risk_both", "seller_short"} & Names),
            Renamed = Table.RenameColumns(Selected, List.Zip({Names, ThresholdFields})),
            WithThreshold = Table.AddColumn(Renamed, "threshold", each minimum, Int64.Type)
        in
            WithThreshold,
    Append = Table.Combine({ForThreshold(30), ForThreshold(50)})
in
    Append
