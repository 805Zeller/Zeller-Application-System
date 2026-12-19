param([string]$WorkspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path)

$apiKey = "$env:GEMINI_API_KEY".Trim()
if (-not $apiKey) { Write-Error "GEMINI_API_KEY not found. Set it first."; exit }

# 0. Sync Google Sheet ("All Jobs" tab) as read-only intake into data\dashboard_raw.json
$memPath = "$WorkspaceRoot\state\candidate_memory.json"
$mem = if (Test-Path $memPath) { Get-Content -Raw -Path $memPath -Encoding UTF8 | ConvertFrom-Json } else { $null }
$sheetId = if ($mem -and $mem.resources) { "$($mem.resources.job_fit_dashboard_sheet_id)".Trim() } else { "" }
$dataDir = "$WorkspaceRoot\data"
New-Item -ItemType Directory -Force -Path $dataDir | Out-Null

if ($sheetId) {
    $sheetCsvUrl = "https://docs.google.com/spreadsheets/d/$sheetId/export?format=csv&gid=0"
    try {
        Write-Host "Syncing latest rows from Google Sheet..." -ForegroundColor Cyan
        $csvRaw = (Invoke-WebRequest -Uri $sheetCsvUrl -UseBasicParsing -TimeoutSec 15).Content
        $lines = $csvRaw -split "`r?`n"
        $csvClean = if ($lines[0] -match '^"?All Jobs"?') { ($lines | Select-Object -Skip 1) -join "`n" } else { $csvRaw }

        $rows = $csvClean | ConvertFrom-Csv
        $headerJson = ($rows[0].PSObject.Properties.Name | ConvertTo-Json -Compress)
        $rowJsons = foreach ($row in $rows) {
            $vals = @($row.PSObject.Properties | ForEach-Object { if ($null -eq $_.Value) { "" } else { "$($_.Value)" } })
            ConvertTo-Json -InputObject $vals -Compress
        }
        $matrixJson = "[`n  $headerJson,`n  " + ($rowJsons -join ",`n  ") + "`n]"
        $matrixJson | Out-File -FilePath "$dataDir\dashboard_raw.json" -Encoding UTF8
        Write-Host "Synced $($rows.Count) rows to data\dashboard_raw.json" -ForegroundColor Green
    } catch {
        Write-Warning "Could not sync Google Sheet. Using existing local file."
    }
} else {
    Write-Warning "resources.job_fit_dashboard_sheet_id not configured in state\candidate_memory.json. Using existing local file."
}

# 1. Load base resume & prepare today's output folder
$resumeText = Get-Content -Raw "$WorkspaceRoot\state\base_resume.txt" -Encoding UTF8 -ErrorAction SilentlyContinue
if ([string]::IsNullOrWhiteSpace($resumeText)) {
    Write-Warning "state\base_resume.txt is empty or missing! Scores may be inaccurate."
}
$todayStr  = Get-Date -Format 'yyyy-MM-dd'
$outputDir = "$WorkspaceRoot\output\$todayStr"
New-Item -ItemType Directory -Force -Path $outputDir | Out-Null

# Load local application_log.json directly
$logPath = "$WorkspaceRoot\state\application_log.json"
$appLog = Get-Content -Raw -Path $logPath -Encoding UTF8 | ConvertFrom-Json
$fitScoresMap = @{}
if ($appLog.fit_scores -and $appLog.fit_scores -is [PSCustomObject]) {
    foreach ($prop in $appLog.fit_scores.PSObject.Properties) {
        $fitScoresMap[$prop.Name] = $prop.Value
    }
}

# 2. Get unscored corporate jobs
$queue = & "$PSScriptRoot\get_unscored_jobs.ps1" -WorkspaceRoot $WorkspaceRoot -JsonOnly | ConvertFrom-Json

# Helper function with 4-tier cascade: Gemini 3.5 -> Gemini 3.1 -> Gemini 3.8 -> Gemini 4 (Hydrogen)
function Invoke-Gemini {
    param(
        [string]$TaskType = "score",
        [string]$Prompt,
        [bool]$JsonOutput = $true
    )
    $payload = @{
        contents = @(@{ parts = @(@{ text = $Prompt }) })
        generationConfig = @{
            temperature = 0.2
            responseMimeType = if ($JsonOutput) { "application/json" } else { "text/plain" }
        }
    } | ConvertTo-Json -Depth 6 -Compress
    $utf8Bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)

    # Cascade: 3.5 default -> 3.1 fallback -> 3.8 backup -> 4.0 (gemini-4-hydrogen) backup
    $modelsToTry = if ($TaskType -eq "score") {
        @("gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-3.8-flash", "gemini-4-hydrogen")
    } else {
        @("gemini-3.5-flash", "gemini-3.1-flash-lite", "gemini-3.8-flash", "gemini-4-hydrogen")
    }

    for ($attempt = 0; $attempt -lt $modelsToTry.Count; $attempt++) {
        $activeModel = $modelsToTry[$attempt]
        $url = "https://generativelanguage.googleapis.com/v1beta/models/${activeModel}:generateContent?key=$apiKey"
        try {
            $res = Invoke-RestMethod -Uri $url -Method Post -ContentType "application/json; charset=utf-8" -Body $utf8Bytes -TimeoutSec 60
            return $res.candidates[0].content.parts[0].text
        } catch {
            $errDetail = if ($_.ErrorDetails.Message) { $_.ErrorDetails.Message } else { $_.Exception.Message }
            if ($attempt -lt ($modelsToTry.Count - 1)) {
                $nextModel = $modelsToTry[$attempt + 1]
                $waitSec = if ($errDetail -match '429|RESOURCE_EXHAUSTED') { 12 } else { 6 }
                Write-Host "  -> $activeModel busy/rate-limited; waiting ${waitSec}s and falling back to $nextModel..." -ForegroundColor DarkYellow
                Start-Sleep -Seconds $waitSec
            } else {
                Write-Warning "All cascade models failed (last: $activeModel): $errDetail"
                return $null
            }
        }
    }
}

$runSummary = @()

foreach ($job in $queue.UnscoredCorporateJobs) {
    Write-Host "Checking: $($job.Title) at $($job.Company)..." -ForegroundColor Cyan

    $sheetContext = @"
Role: $($job.Title)
Company: $($job.Company)
Location: $($job.Location) ($($job.WorkType))
Compensation: $($job.Pay)
Role Summary & Fit Notes: $($job.WhyItFits)
Potential Gaps: $($job.Gap)
"@

    # 3. Download page & extract visible text + embedded JSON-LD
    $webText = ""
    try {
        $headers = @{ "User-Agent" = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36" }
        $rawHtml = (Invoke-WebRequest -Uri $job.Url -Headers $headers -UseBasicParsing -TimeoutSec 15).Content
        $jsonLdMatches = [regex]::Matches($rawHtml, '<script[^>]*type=["'']application/ld\+json["''][^>]*>([\s\S]*?)</script>', 'IgnoreCase')
        $jsonLdText = ($jsonLdMatches | ForEach-Object { $_.Groups[1].Value }) -join " "
        $visibleText = ($rawHtml -replace '<script[^>]*>[\s\S]*?</script>', '' `
                                 -replace '<style[^>]*>[\s\S]*?</style>', '' `
                                 -replace '<[^>]+>', ' ' `
                                 -replace '[\x00-\x1F\x7F]', ' ' `
                                 -replace '\s+', ' ').Trim()
        $webText = "$jsonLdText`n$visibleText".Trim()
        if ($webText.Length -gt 12000) { $webText = $webText.Substring(0, 12000) }
    } catch {
        Write-Host "  -> Live page blocked/unavailable; scoring from Google Sheet job notes..." -ForegroundColor DarkYellow
    }

    $combinedJd = if ($webText.Length -ge 300) {
        "$sheetContext`n`nLIVE JOB PAGE TEXT:`n$webText"
    } else {
        "$sheetContext`n`n(Note: Live career page required browser JS; evaluate using the detailed Role Summary, Fit Notes, and Gaps above.)"
    }

    # 4. Score using 3.5 -> 3.1 -> 3.8 -> 4.0 cascade
    $scorePrompt = @"
Score this job fit from 0 to 100 based on my resume (70% required skills/domain fit, 30% preferred qualifications).
Never return 0 unless the role is completely unrelated to marketing operations, program management, or creative/AI operations.
Return ONLY valid JSON: {"score": 85, "summary": "one sentence why", "gaps": ["skill1"]}

RESUME:
$resumeText

JOB DETAILS:
$combinedJd
"@
    $rawScore = Invoke-Gemini -TaskType "score" -Prompt $scorePrompt
    if (-not $rawScore) { continue }

    $scoreResult = $rawScore | ConvertFrom-Json
    $scoreVal = [int]$scoreResult.score
    $resumeFile = "N/A (Below 80%)"

    # 5. Tailor resume if 80% or higher; only mark job done if rendering succeeds
    if ($scoreVal -ge 80) {
        Write-Host "  -> MATCH ($scoreVal%): Pausing 5s then tailoring resume locally..." -ForegroundColor Green
        Start-Sleep -Seconds 5
        $templateHtml = Get-Content -Raw "$PSScriptRoot\ats_template.html" -Encoding UTF8 -ErrorAction SilentlyContinue
        $tailorPrompt = @"
Tailor my resume for this job without inventing experience. Fill in the HTML template below with my tailored summary, skills, and bullet points.
Return ONLY valid HTML (no markdown code fences).

HTML TEMPLATE:
$templateHtml

RESUME:
$resumeText

JOB DETAILS:
$combinedJd
"@
        $tailoredHtml = Invoke-Gemini -TaskType "tailor" -Prompt $tailorPrompt -JsonOutput $false
        if ($tailoredHtml) {
            $tailoredHtml = ($tailoredHtml -replace '^```html\s*', '' -replace '```\s*$', '').Trim()
            $safeName = "$($job.Company)_$($job.Title)" -replace '[^a-zA-Z0-9]', '_'
            $htmlFile = "$outputDir\${safeName}.html"
            $tailoredHtml | Out-File -FilePath $htmlFile -Encoding UTF8

            & "$PSScriptRoot\render_document.ps1" -InputHtmlPath $htmlFile -OutputDir $outputDir -BaseFileName $safeName
            $resumeFile = "$outputDir\${safeName}.pdf"

            $fitScoresMap["row_$($job.SheetRow)"] = $scoreVal
            $appLog | Add-Member -MemberType NoteProperty -Name "fit_scores" -Value $fitScoresMap -Force
            $appLog | ConvertTo-Json -Depth 10 | Out-File -FilePath $logPath -Encoding UTF8
        } else {
            Write-Warning "  -> Tailoring failed across all models; leaving row_$($job.SheetRow) unlogged for retry."
            continue
        }
    } else {
        Write-Host "  -> Skipped ($scoreVal%)" -ForegroundColor DarkGray
        $fitScoresMap["row_$($job.SheetRow)"] = $scoreVal
        $appLog | Add-Member -MemberType NoteProperty -Name "fit_scores" -Value $fitScoresMap -Force
        $appLog | ConvertTo-Json -Depth 10 | Out-File -FilePath $logPath -Encoding UTF8
    }

    $runSummary += [PSCustomObject]@{
        Score      = "$scoreVal%"
        Company    = $job.Company
        Title      = $job.Title
        Summary    = $scoreResult.summary
        ResumePath = $resumeFile
        ApplyLink  = $job.Url
    }

    # 6s pacing keeps Gemini 3.5 / 3.1 comfortably below their 15 RPM limit
    Start-Sleep -Seconds 6
}

# 6. Save local CSV summary & display table in PowerShell
if ($runSummary.Count -gt 0) {
    $summaryCsv = "$outputDir\scores_summary.csv"
    $runSummary | Sort-Object { [int]($_.Score -replace '%','') } -Descending | Export-Csv -Path $summaryCsv -NoTypeInformation -Encoding UTF8

    Write-Host "`n=== RUN SUMMARY (Sorted Highest to Lowest) ===" -ForegroundColor Yellow
    $runSummary | Sort-Object { [int]($_.Score -replace '%','') } -Descending | Format-Table Score, Company, Title, ResumePath -AutoSize
    Write-Host "Full CSV report saved to: $summaryCsv" -ForegroundColor Green
} else {
    Write-Host "`nNo new corporate jobs needed scoring in this run." -ForegroundColor Yellow
}
