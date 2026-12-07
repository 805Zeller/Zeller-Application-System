param(
    [string]$WorkspaceRoot = "",
    [switch]$RefreshDocs
)
$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) { $WorkspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path }

$mem = Get-Content -Raw -Path "$WorkspaceRoot\state\candidate_memory.json" -Encoding UTF8 | ConvertFrom-Json
$sheetId = $mem.resources.job_fit_dashboard_sheet_id
$baseDocId = $mem.resources.base_resume_doc_id
$accDocId = $mem.resources.accomplishments_doc_id

if ($RefreshDocs -or -not (Test-Path "$WorkspaceRoot\data\base_resume.md")) {
    Write-Host "Syncing Base Resume ($baseDocId)..."
    $baseText = gdocs readonly read $baseDocId --comments=false
    $baseText | Set-Content -Path "$WorkspaceRoot\data\base_resume.md" -Encoding UTF8
}

if ($RefreshDocs -or -not (Test-Path "$WorkspaceRoot\data\accomplishments.md")) {
    Write-Host "Syncing Accomplishment File ($accDocId)..."
    $accText = gdocs readonly read $accDocId --comments=false
    $accText | Set-Content -Path "$WorkspaceRoot\data\accomplishments.md" -Encoding UTF8
}

Write-Host "Syncing Job Fit Dashboard ($sheetId)..."
$sheetLines = gsheets readonly read-all $sheetId --markdown-links --json
$cleanJson = ($sheetLines | Where-Object { $_ -notmatch '^--- .* ---$' }) -join "`n"
$cleanJson | Set-Content -Path "$WorkspaceRoot\data\dashboard_raw.json" -Encoding UTF8

Write-Host "Sync complete."
