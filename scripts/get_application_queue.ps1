param(
    [string]$WorkspaceRoot = "",
    [switch]$IgnoreWindow,
    [switch]$JsonOnly
)
$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) { $WorkspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path }

$logPath = "$WorkspaceRoot\state\application_log.json"
$rawPath = "$WorkspaceRoot\data\dashboard_raw.json"

$appLog = Get-Content -Raw -Path $logPath -Encoding UTF8 | ConvertFrom-Json
$rows = Get-Content -Raw -Path $rawPath -Encoding UTF8 | ConvertFrom-Json

# 1. Check Operating Window (6:00 AM - 5:00 PM Pacific Time)
$tz = [System.TimeZoneInfo]::FindSystemTimeZoneById("Pacific Standard Time")
$nowPt = [System.TimeZoneInfo]::ConvertTimeFromUtc((Get-Date).ToUniversalTime(), $tz)
$todayStr = $nowPt.ToString("yyyy-MM-dd")
$inWindow = ($nowPt.Hour -ge $appLog.operating_hours.start_hour) -and ($nowPt.Hour -lt $appLog.operating_hours.end_hour)

# 2. Check Daily Quota (50/day + optional manual override for today)
$todaySubmissions = @($appLog.submissions | Where-Object { $_.date_pt -eq $todayStr })
$effectiveQuota = [int]$appLog.daily_quota
if ($appLog.manual_override_date -eq $todayStr) {
    $effectiveQuota += [int]$appLog.manual_override_extra_quota
}
$quotaRemaining = [Math]::Max(0, $effectiveQuota - $todaySubmissions.Count)

# 3. Check 5-Minute Anti-Spam Cooldown
$cooldownSecondsRemaining = 0
if (-not [string]::IsNullOrWhiteSpace($appLog.last_submitted_at)) {
    $lastTime = [DateTimeOffset]::Parse($appLog.last_submitted_at)
    $elapsed = ([DateTimeOffset]::UtcNow - $lastTime).TotalSeconds
    if ($elapsed -lt $appLog.min_interval_seconds) {
        $cooldownSecondsRemaining = [int][Math]::Ceiling($appLog.min_interval_seconds - $elapsed)
    }
}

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
    if ([string]::IsNullOrWhiteSpace($url)) {
        return @{ IsCorporate = $false; Reason = "Missing URL" }
    }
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

$readyQueue = @()
$blockedLinks = @()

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
    $url = Extract-Url $(if ($r.Count -gt 10) { "$($r[10])" } else { "" })
    $check = Test-CorporateUrl $url

    $rowKey = "row_$sheetRow"
    $fitScore = $null
    $colOScore = if ($r.Count -gt 14) { "$($r[14])".Trim() } else { "" }
    if ($appLog.fit_scores -and ($appLog.fit_scores.PSObject.Properties.Name -contains $rowKey)) {
        $fitScore = [int]$appLog.fit_scores.$rowKey
    } elseif ($colOScore -match '^(\d+)%?$') {
        $fitScore = [int]$Matches[1]
    }

    $fitRank = switch ($fit) {
        "Excellent" { 1 }
        "Good"      { 2 }
        default     { 3 }
    }
    $scoreTier = if ($null -eq $fitScore) { 1 } elseif ($fitScore -ge 90) { 0 } elseif ($fitScore -ge 80) { 2 } else { 9 }

    $item = [PSCustomObject]@{
        SheetRow    = $sheetRow
        Fit         = $fit
        FitScore    = $fitScore
        FitRank     = $fitRank
        ScoreTier   = $scoreTier
        Status      = $status
        TailoredVer = if ($r.Count -gt 12) { "$($r[12])".Trim() } else { "" }
        Company     = $company
        Title       = $title
        Location    = if ($r.Count -gt 3) { "$($r[3])".Trim() } else { "" }
        WorkType    = if ($r.Count -gt 4) { "$($r[4])".Trim() } else { "" }
        Pay         = if ($r.Count -gt 5) { "$($r[5])".Trim() } else { "" }
        WhyItFits   = if ($r.Count -gt 8) { "$($r[8])".Trim() } else { "" }
        Gap         = if ($r.Count -gt 9) { "$($r[9])".Trim() } else { "" }
        Url         = $url
        LinkCheck   = $check.Reason
    }

    if ($check.IsCorporate) {
        if ($fit -in @("Excellent", "Good") -and ($null -eq $fitScore -or $fitScore -ge 80)) {
            $readyQueue += $item
        }
    } else {
        $blockedLinks += $item
    }
}

$sortedQueue = @($readyQueue | Sort-Object FitRank, ScoreTier, @{Expression={ if ($null -eq $_.FitScore) { 0 } else { -$_.FitScore } }}, SheetRow)

$result = [PSCustomObject]@{
    NowPacific               = $nowPt.ToString("yyyy-MM-dd HH:mm:ss")
    InOperatingWindow        = ($inWindow -or $IgnoreWindow.IsPresent)
    SubmittedToday           = $todaySubmissions.Count
    EffectiveDailyQuota      = $effectiveQuota
    QuotaRemainingToday      = $quotaRemaining
    CooldownSecondsRemaining = $cooldownSecondsRemaining
    ReadyCorporateCount      = $sortedQueue.Count
    BlockedNonCorporateCount = $blockedLinks.Count
    NextEligibleJobs         = @($sortedQueue | Select-Object -First 15)
    BlockedNonCorporateJobs  = $blockedLinks
}

if ($JsonOnly) {
    $result | ConvertTo-Json -Depth 6
} else {
    Write-Host "Pacific Time       : $($result.NowPacific) (In 6am-5pm Window: $($result.InOperatingWindow))"
    Write-Host "Daily Quota        : $($result.SubmittedToday) / $($result.EffectiveDailyQuota) submitted today ($($result.QuotaRemainingToday) remaining)"
    Write-Host "Rate-Limit Cooldown: $($result.CooldownSecondsRemaining)s remaining"
    Write-Host "Ready Corporate    : $($result.ReadyCorporateCount) jobs (Excellent/Good)"
    Write-Host "Flagged Non-Corp   : $($result.BlockedNonCorporateCount) jobs"
}
