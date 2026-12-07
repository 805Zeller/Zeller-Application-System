param(
    [string]$WorkspaceRoot = "",
    [switch]$JsonOnly
)
$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) { $WorkspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path }

$logPath = "$WorkspaceRoot\state\application_log.json"
$rawPath = "$WorkspaceRoot\data\dashboard_raw.json"

$appLog = Get-Content -Raw -Path $logPath -Encoding UTF8 | ConvertFrom-Json
$rows = Get-Content -Raw -Path $rawPath -Encoding UTF8 | ConvertFrom-Json

$aggregators = @(
    "linkedin.com", "monster.com", "careerbuilder.com", "indeed.com",
    "theladders.com", "builtin.com", "builtinla.com", "builtinsf.com",
    "remotive.com", "startup.jobs", "wellfound.com", "weworkremotely.com",
    "simplify.jobs", "jobicy.com", "stillopen.work", "themuse.com",
    "remoterocketship.com", "generalcatalyst.com", "creonjobs.com",
    "career.io", "worqstrap.com", "upliftgtm.com", "thinkadvertisingjobs.com",
    "globalremotehq.com", "applyre.com", "glassdoor.com", "ziprecruiter.com"
)

function Extract-Url([string]$cell) {
    if ([string]::IsNullOrWhiteSpace($cell)) { return "" }
    if ($cell -match '\((https?://[^\)]+)\)') { return $Matches[1] }
    if ($cell -match '(https?://\S+)') { return $Matches[1] }
    return $cell.Trim()
}

function Test-CorporateUrl([string]$url) {
    if ([string]::IsNullOrWhiteSpace($url)) { return @{ IsCorporate = $false; Reason = "Missing URL" } }
    try {
        $uri = [System.Uri]$url
        $hostName = $uri.Host.ToLower() -replace '^www\.', ''
        $path = $uri.AbsolutePath
    } catch {
        return @{ IsCorporate = $false; Reason = "Invalid URL" }
    }
    foreach ($agg in $aggregators) {
        if ($hostName -eq $agg -or $hostName.EndsWith(".$agg")) {
            return @{ IsCorporate = $false; Reason = "Aggregator ($hostName)" }
        }
    }
    if (($hostName -match 'greenhouse\.io$' -and $path -notmatch '/jobs/\d+') -or
        ($hostName -match 'ashbyhq\.com$' -and ($path.Trim('/').Split('/').Count -lt 2)) -or
        ($path -eq '/company/careers/' -and [string]::IsNullOrWhiteSpace($uri.Query))) {
        return @{ IsCorporate = $false; Reason = "Board Root Missing Specific Job Link ($hostName)" }
    }
    return @{ IsCorporate = $true; Reason = "Corporate ($hostName)" }
}

$unscoredCorporate = @()
$flaggedNonCorporate = @()
$alreadyScoredCount = 0

for ($i = 1; $i -lt $rows.Count; $i++) {
    $r = $rows[$i]
    if ($null -eq $r -or $r.Count -eq 0) { continue }
    $fit = if ($r.Count -gt 0) { "$($r[0])".Trim() } else { "" }
    $title = if ($r.Count -gt 1) { "$($r[1])".Trim() } else { "" }
    $company = if ($r.Count -gt 2) { "$($r[2])".Trim() } else { "" }
    if ([string]::IsNullOrWhiteSpace($fit) -and [string]::IsNullOrWhiteSpace($title)) { continue }
    $status = if ($r.Count -gt 11) { "$($r[11])".Trim() } else { "" }
    if ($status -in @("Applied", "Passed")) { continue }

    $sheetRow = $i + 1
    $rowKey = "row_$sheetRow"
    $colOScore = if ($r.Count -gt 14) { "$($r[14])".Trim() } else { "" }
    $hasScore = ($appLog.fit_scores -and ($appLog.fit_scores.PSObject.Properties.Name -contains $rowKey)) -or ($colOScore -match '^\d+%?$')

    if ($hasScore) {
        $alreadyScoredCount++
        continue
    }

    $url = Extract-Url $(if ($r.Count -gt 10) { "$($r[10])" } else { "" })
    $check = Test-CorporateUrl $url
    $fitRank = switch ($fit) { "Excellent" { 1 } "Good" { 2 } default { 3 } }

    $item = [PSCustomObject]@{
        SheetRow  = $sheetRow
        Fit       = $fit
        FitRank   = $fitRank
        Status    = $status
        Company   = $company
        Title     = $title
        Location  = if ($r.Count -gt 3) { "$($r[3])".Trim() } else { "" }
        WorkType  = if ($r.Count -gt 4) { "$($r[4])".Trim() } else { "" }
        Pay       = if ($r.Count -gt 5) { "$($r[5])".Trim() } else { "" }
        WhyItFits = if ($r.Count -gt 8) { "$($r[8])".Trim() } else { "" }
        Gap       = if ($r.Count -gt 9) { "$($r[9])".Trim() } else { "" }
        Url       = $url
        LinkCheck = $check.Reason
    }

    if ($check.IsCorporate) {
        $unscoredCorporate += $item
    } else {
        $flaggedNonCorporate += $item
    }
}

$sortedUnscored = @($unscoredCorporate | Sort-Object FitRank, SheetRow)

$out = [PSCustomObject]@{
    AlreadyScoredActiveCount   = $alreadyScoredCount
    UnscoredCorporateCount     = $sortedUnscored.Count
    FlaggedNonCorporateCount   = $flaggedNonCorporate.Count
    UnscoredCorporateJobs      = $sortedUnscored
    FlaggedNonCorporateJobs    = $flaggedNonCorporate
}

if ($JsonOnly) {
    $out | ConvertTo-Json -Depth 6
} else {
    Write-Host "Already Scored Active Jobs : $($out.AlreadyScoredActiveCount)"
    Write-Host "Unscored Corporate Jobs    : $($out.UnscoredCorporateCount)"
    Write-Host "Flagged Non-Corporate Jobs : $($out.FlaggedNonCorporateCount)"
}
