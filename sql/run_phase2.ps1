param(
    [string]$Psql = 'psql',
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$dataDirectory = Join-Path (Resolve-Path -LiteralPath $ProjectRoot).Path 'data'
$stagingDirectory = Join-Path $dataDirectory '.phase2-export'
$processedDirectory = Join-Path $dataDirectory 'processed'
$rawTables = @('orders', 'order_items', 'customers', 'sellers', 'products')
$outputFiles = @(
    'order_fact.csv', 'seller_orders.csv', 'kpi_overall.csv', 'kpi_month.csv',
    'kpi_state.csv', 'reconciliation.csv', 'spot_checks.csv'
)

foreach ($table in $rawTables) {
    $rawFile = Join-Path $dataDirectory ('raw/olist_{0}_dataset.csv' -f $table)
    if (-not (Test-Path -LiteralPath $rawFile -PathType Leaf)) { throw "Missing source CSV: $rawFile" }
}
# A concurrent run in the same project stops before using the database or exports.
New-Item -ItemType Directory -Path $stagingDirectory -ErrorAction Stop | Out-Null
Push-Location -LiteralPath $dataDirectory
try {
    # Standard PGHOST/PGPORT/PGDATABASE/PGUSER/PGPASSFILE settings apply.
    & $Psql -X -w -v ON_ERROR_STOP=1 -f (Join-Path $PSScriptRoot 'run.sql')
    if ($LASTEXITCODE -ne 0) { throw "PostgreSQL pipeline failed with exit code $LASTEXITCODE." }

    [void][IO.Directory]::CreateDirectory($processedDirectory)
    foreach ($file in $outputFiles) {
        Move-Item -LiteralPath (Join-Path $stagingDirectory $file) -Destination (Join-Path $processedDirectory $file) -Force
    }
    Write-Output "Verified SQL exports: $processedDirectory"
} finally {
    Pop-Location
    foreach ($file in $outputFiles) {
        $stagedFile = Join-Path $stagingDirectory $file
        if (Test-Path -LiteralPath $stagedFile -PathType Leaf) { Remove-Item -LiteralPath $stagedFile }
    }
    [IO.Directory]::Delete($stagingDirectory)
}
