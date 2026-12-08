(fileName as text, columnTypes as list) as table =>
let
    Raw = Csv.Document(
        File.Contents(ProcessedFolder & "\" & fileName),
        [Delimiter = ",", Encoding = 65001, QuoteStyle = QuoteStyle.Csv]
    ),
    Headers = Table.PromoteHeaders(Raw, [PromoteAllScalars = true]),
    Names = List.Transform(columnTypes, each _{0}),
    Selected = Table.SelectColumns(Headers, Names),
    Nulls = Table.ReplaceValue(Selected, "", null, Replacer.ReplaceValue, Names),
    Typed = Table.TransformColumnTypes(Nulls, columnTypes, "en-US")
in
    Typed
