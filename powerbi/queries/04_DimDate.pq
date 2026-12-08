let
    Start = #date(2017, 1, 1),
    Finish = #date(2018, 8, 31),
    Dates = Table.FromColumns({List.Dates(Start, Duration.Days(Finish - Start) + 1, #duration(1, 0, 0, 0))}, {"date"}),
    Typed = Table.TransformColumnTypes(Dates, {{"date", type date}}),
    Label = Table.AddColumn(Typed, "month_label", each Date.ToText([date], [Format = "yyyy-MM", Culture = "en-US"]), type text),
    SortedMonth = Table.AddColumn(Label, "month_sort", each 100 * Date.Year([date]) + Date.Month([date]), Int64.Type)
in
    SortedMonth
