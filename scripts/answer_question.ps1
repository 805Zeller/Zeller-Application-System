param(
    [string]$Company = "",
    [string[]]$Models = @(
        "gemini-3.5-flash-lite",
        "gemini-3.1-flash-lite",
        "gemini-3.6-flash",
        "gemini-3.8-flash",
        "gemini-4-hydrogen"
    )
)

# 1. Check for API key
if (-not $env:GEMINI_API_KEY) {
    Write-Host "ERROR: GEMINI_API_KEY environment variable is not set." -ForegroundColor Red
    Write-Host 'Run: $env:GEMINI_API_KEY = "your-api-key-here"' -ForegroundColor Yellow
    exit 1
}

# 2. Grab the question from your clipboard
$question = Get-Clipboard -Raw
if ([string]::IsNullOrWhiteSpace($question)) {
    Write-Host "Clipboard is empty. Copy an application question first, then run this script." -ForegroundColor Yellow
    exit 1
}
$question = $question.Trim()

# 3. Load existing answer cache
$cachePath = Join-Path $PSScriptRoot "..\state\answer_cache.json"
if (-not (Test-Path $cachePath)) {
    "[]" | Set-Content -Path $cachePath -Encoding UTF8
}
$cacheJson = Get-Content -Path $cachePath -Raw
$cache = $cacheJson | ConvertFrom-Json
if ($null -eq $cache) { $cache = @() }

# 4. Build the prompt for Gemini
$companyContext = if ($Company) { "Target company: $Company." } else { "" }
$prompt = @"
You are helping a job applicant answer an open-ended application question.
$companyContext

Here is the applicant's approved answer cache (JSON):
$cacheJson

Application question:
"$question"

Instructions:
1. If a cached answer closely matches this question, reuse it verbatim (only lightly adjusting the company name if needed).
2. If no cached answer matches, write a concise, natural, first-person response (2-4 sentences) suitable for a job application text box.
3. Return ONLY the final answer text—no intro, no quotes, no markdown.
"@

$body = @{
    contents = @(
        @{
            parts = @(
                @{ text = $prompt }
            )
        }
    )
} | ConvertTo-Json -Depth 10

Write-Host "`nQuestion:" -ForegroundColor Cyan
Write-Host $question
Write-Host "`nChecking cache & generating answer..." -ForegroundColor DarkGray

# 5. Try models in fallback order
$answer = $null
$usedModel = $null

foreach ($model in $Models) {
    $uri = "https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=$($env:GEMINI_API_KEY)"
    Write-Host "Trying $model..." -ForegroundColor DarkGray

    try {
        $response = Invoke-RestMethod -Uri $uri -Method Post -ContentType "application/json; charset=utf-8" -Body ([System.Text.Encoding]::UTF8.GetBytes($body))
        $candidateText = $response.candidates[0].content.parts[0].text
        if (-not [string]::IsNullOrWhiteSpace($candidateText)) {
            $answer = $candidateText.Trim()
            $usedModel = $model
            break
        }
    } catch {
        $statusCode = $null
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
            $statusCode = [int]$_.Exception.Response.StatusCode
        }
        $errDetail = if ($statusCode) { "HTTP $statusCode" } else { $_.Exception.Message }
        Write-Host "  -> $model failed ($errDetail). Falling back..." -ForegroundColor Yellow
        Start-Sleep -Milliseconds 500
    }
}

if (-not $answer) {
    Write-Host "`nERROR: All fallback models failed." -ForegroundColor Red
    exit 1
}

# 6. Copy answer to clipboard and display it
$answer | Set-Clipboard
Write-Host "`n--- READY TO PASTE (Copied to Clipboard | Model: $usedModel) ---" -ForegroundColor Green
Write-Host $answer
Write-Host "----------------------------------------------------------------`n" -ForegroundColor Green

# 7. Prompt to save to local cache
$save = Read-Host "Save this answer to your local cache? (y/n)"
if ($save -match "^[Yy]") {
    $topic = Read-Host "Short topic name (e.g., leadership_style, salary, remote_work)"
    $edited = Read-Host "Press Enter to save as-is, OR paste your edited version"
    $finalAnswer = if ([string]::IsNullOrWhiteSpace($edited)) { $answer } else { $edited.Trim() }

    $newEntry = [PSCustomObject]@{
        topic            = $topic
        sample_questions = @($question)
        approved_answer  = $finalAnswer
    }

    $cacheList = [System.Collections.ArrayList]@($cache)
    $null = $cacheList.Add($newEntry)
    $cacheList | ConvertTo-Json -Depth 5 | Set-Content -Path $cachePath -Encoding UTF8
    Write-Host "Saved to state\answer_cache.json!" -ForegroundColor Green
}