param(
    [Parameter(Mandatory=$true)][string]$ScoresJson,
    [string]$WorkspaceRoot = ""
)
$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) { $WorkspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path }

# $ScoresJson format: '[{"row":101,"score":94},{"row":130,"score":88}]'
$items = $ScoresJson | ConvertFrom-Json
if ($items -isnot [System.Array]) { $items = @($items) }

$mem = Get-Content -Raw -Path "$WorkspaceRoot\state\candidate_memory.json" -Encoding UTF8 | ConvertFrom-Json
$sheetId = $mem.resources.job_fit_dashboard_sheet_id
$tabName = $mem.resources.job_fit_dashboard_tab
$logPath = "$WorkspaceRoot\state\application_log.json"
$appLog = Get-Content -Raw -Path $logPath -Encoding UTF8 | ConvertFrom-Json

if (-not $appLog.fit_scores) {
    $appLog | Add-Member -NotePropertyName "fit_scores" -NotePropertyValue ([PSCustomObject]@{}) -Force
}

$ops = @(
    @{
        op    = "write"
        range = "'$tabName'!O1"
        data  = @(,@("Fit Score %"))
    }
)

foreach ($it in $items) {
    $r = [int]$it.row
    $s = [int]$it.score
    $rowKey = "row_$r"
    $appLog.fit_scores | Add-Member -NotePropertyName $rowKey -NotePropertyValue $s -Force
    $ops += @{
        op    = "write"
        range = "'$tabName'!O$r"
        data  = @(,@("$s%"))
    }
}

$appLog | ConvertTo-Json -Depth 6 | Set-Content -Path $logPath -Encoding UTF8

$tmpBatch = Join-Path $env:TEMP ("gsheets_scores_" + [guid]::NewGuid().ToString("N") + ".json")
try {
    [System.IO.File]::WriteAllText($tmpBatch, (ConvertTo-Json -InputObject $ops -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    $env:AGY_ACCOUNT = $mem.resources.google_drive_account
    gsheets mutate batch $sheetId -f $tmpBatch
} finally {
    Remove-Item $tmpBatch -ErrorAction SilentlyContinue
}

Write-Host "Saved $($items.Count) fit score(s) to state/application_log.json and Column O of Job Fit Dashboard."
