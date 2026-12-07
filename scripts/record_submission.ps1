param(
    [Parameter(Mandatory=$true)][int]$SheetRow,
    [Parameter(Mandatory=$true)][string]$Company,
    [Parameter(Mandatory=$true)][string]$Title,
    [Parameter(Mandatory=$true)][int]$FitScore,
    [Parameter(Mandatory=$true)][string]$ResumeFilePath,
    [string]$CoverLetterFilePath = "",
    [string]$DriveParentFolderId = "",
    [string]$WorkspaceRoot = ""
)
$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($WorkspaceRoot)) { $WorkspaceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path }

$mem = Get-Content -Raw -Path "$WorkspaceRoot\state\candidate_memory.json" -Encoding UTF8 | ConvertFrom-Json
$sheetId = $mem.resources.job_fit_dashboard_sheet_id
$tabName = $mem.resources.job_fit_dashboard_tab
if ([string]::IsNullOrWhiteSpace($DriveParentFolderId)) {
    $DriveParentFolderId = $mem.resources.google_drive_folder_id
}

function Upload-ToDrive([string]$filePath, [string]$parentId) {
    $env:AGY_ACCOUNT = $mem.resources.google_drive_account
    if ([string]::IsNullOrWhiteSpace($parentId)) {
        $out = gdrive mutate upload $filePath
    } else {
        $out = gdrive mutate upload $filePath --parent $parentId
    }
    $joined = ($out -join "`n")
    $url = ""
    if ($joined -match '(https://drive\.google\.com/\S+)') {
        $url = $Matches[1]
    } elseif ($joined -match 'ID:\s*([A-Za-z0-9_-]+)') {
        $fileId = $Matches[1]
        $url = (gdrive readonly url $fileId | Select-Object -First 1).Trim()
    }
    if ([string]::IsNullOrWhiteSpace($url)) {
        throw "Could not extract Google Drive URL from upload output: $joined"
    }
    return $url
}

# 1. Upload Resume to Google Drive
$resumeName = [System.IO.Path]::GetFileName($ResumeFilePath)
Write-Host "Uploading resume $resumeName to Google Drive..."
$resumeDriveUrl = Upload-ToDrive -filePath $ResumeFilePath -parentId $DriveParentFolderId

# 2. Upload Cover Letter if provided
$coverName = ""
$coverDriveUrl = ""
if (-not [string]::IsNullOrWhiteSpace($CoverLetterFilePath) -and (Test-Path $CoverLetterFilePath)) {
    $coverName = [System.IO.Path]::GetFileName($CoverLetterFilePath)
    Write-Host "Uploading cover letter $coverName to Google Drive..."
    $coverDriveUrl = Upload-ToDrive -filePath $CoverLetterFilePath -parentId $DriveParentFolderId
}

# 3. Update Job Fit Dashboard Columns L, M, and N
$resumeFormula = "=HYPERLINK(`"$resumeDriveUrl`", `"$resumeName`")"
$rowValues = if ([string]::IsNullOrWhiteSpace($coverDriveUrl)) {
    @(@("Applied", $resumeFormula))
} else {
    $coverFormula = "=HYPERLINK(`"$coverDriveUrl`", `"$coverName`")"
    @(@("Applied", $resumeFormula, $coverFormula))
}
$targetRange = if ([string]::IsNullOrWhiteSpace($coverDriveUrl)) {
    "'$tabName'!L${SheetRow}:M${SheetRow}"
} else {
    "'$tabName'!L${SheetRow}:N${SheetRow}"
}

$batchPayload = @(
    @{
        op    = "write"
        range = $targetRange
        data  = $rowValues
    }
) | ConvertTo-Json -Depth 5
$batchPayload = "[$batchPayload]" # Ensure JSON array in PS 5.1 when single element
if ($batchPayload.StartsWith("[[")) { $batchPayload = $batchPayload.Substring(1, $batchPayload.Length - 2) }

$tmpBatch = Join-Path $env:TEMP ("gsheets_batch_" + [guid]::NewGuid().ToString("N") + ".json")
try {
    [System.IO.File]::WriteAllText($tmpBatch, $batchPayload, (New-Object System.Text.UTF8Encoding($false)))
    $env:AGY_ACCOUNT = $mem.resources.google_drive_account
    gsheets mutate batch $sheetId -f $tmpBatch
} finally {
    Remove-Item $tmpBatch -ErrorAction SilentlyContinue
}

# 4. Log Submission Timestamp & Increment Daily Quota Counter
$logPath = "$WorkspaceRoot\state\application_log.json"
$appLog = Get-Content -Raw -Path $logPath -Encoding UTF8 | ConvertFrom-Json
$tz = [System.TimeZoneInfo]::FindSystemTimeZoneById("Pacific Standard Time")
$nowUtc = [DateTimeOffset]::UtcNow
$nowPt = [System.TimeZoneInfo]::ConvertTimeFromUtc($nowUtc.UtcDateTime, $tz)

$entry = [PSCustomObject]@{
    sheet_row          = $SheetRow
    company            = $Company
    title              = $Title
    fit_score          = $FitScore
    resume_file        = $resumeName
    resume_drive_url   = $resumeDriveUrl
    cover_letter_file  = $coverName
    cover_drive_url    = $coverDriveUrl
    submitted_at_utc   = $nowUtc.ToString("o")
    date_pt            = $nowPt.ToString("yyyy-MM-dd")
    time_pt            = $nowPt.ToString("HH:mm:ss")
}

$subs = @($appLog.submissions) + $entry
$appLog.submissions = $subs
$appLog.last_submitted_at = $nowUtc.ToString("o")
$rowKey = "row_$SheetRow"
if (-not $appLog.fit_scores) {
    $appLog | Add-Member -NotePropertyName "fit_scores" -NotePropertyValue ([PSCustomObject]@{}) -Force
}
$appLog.fit_scores | Add-Member -NotePropertyName $rowKey -NotePropertyValue $FitScore -Force

$appLog | ConvertTo-Json -Depth 6 | Set-Content -Path $logPath -Encoding UTF8
Write-Host "Recorded submission for Row $SheetRow ($Company - $Title)."
