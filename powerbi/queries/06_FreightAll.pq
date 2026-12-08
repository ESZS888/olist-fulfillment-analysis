ReadOlistCsv("freight_bands.csv", {
    {"freight_band", type text}, {"lower_brl_exclusive", Currency.Type},
    {"upper_brl_inclusive", Currency.Type}, {"compared_orders", Int64.Type}, {"late_orders", Int64.Type}
})
