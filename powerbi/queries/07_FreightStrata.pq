let
    Source = ReadOlistCsv("freight_stratified.csv", {
        {"route_type", type text}, {"weight_band", type text}, {"freight_band", type text},
        {"compared_orders", Int64.Type}, {"late_orders", Int64.Type}
    }),
    RouteNames = [same_state = "同州", cross_state = "跨州"],
    WeightKeys = {"lt_500g", "500_to_lt_1000g", "1000_to_lt_3000g", "ge_3000g"},
    WeightNames = {"<0.5 kg", "0.5 至 <1 kg", "1 至 <3 kg", "≥3 kg"},
    WithRoute = Table.AddColumn(Source, "route_label", each Record.Field(RouteNames, [route_type]), type text),
    WithWeightOrder = Table.AddColumn(WithRoute, "weight_order", each List.PositionOf(WeightKeys, [weight_band]), Int64.Type),
    WithWeightName = Table.AddColumn(WithWeightOrder, "weight_label", each WeightNames{[weight_order]}, type text)
in
    WithWeightName
