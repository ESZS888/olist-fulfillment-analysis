let
    Source = ReadOlistCsv("order_fact.csv", {
        {"order_id", type text}, {"purchase_date", type date}, {"customer_state", type text},
        {"order_count", Int64.Type}, {"otd_eligible_flag", Int64.Type}, {"on_time_flag", Int64.Type},
        {"late_flag", Int64.Type}, {"duration_eligible_flag", Int64.Type},
        {"delivery_days", type number}, {"freight_comparable_flag", Int64.Type},
        {"comparable_freight_brl", Currency.Type}
    }),
    Destination = Table.ReplaceValue(Source, null, "未标注", Replacer.ReplaceValue, {"customer_state"})
in
    Destination
