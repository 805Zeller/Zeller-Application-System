param(
    [Parameter(Mandatory=$true)][string]$InputHtmlPath,
    [Parameter(Mandatory=$true)][string]$OutputDir,
    [Parameter(Mandatory=$true)][string]$BaseFileName
)
$ErrorActionPreference = "Stop"

$soffice = "C:\Program Files\LibreOffice\program\soffice.exe"
if (-not (Test-Path $soffice)) {
    throw "LibreOffice soffice.exe not found at $soffice"
}

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
$tempProfile = Join-Path $env:TEMP ("lo_profile_" + [guid]::NewGuid().ToString("N"))
$profileUri = "file:///" + ($tempProfile -replace '\\', '/')

try {
    & $soffice "-env:UserInstallation=$profileUri" --headless --convert-to pdf --outdir $OutputDir $InputHtmlPath | Out-Null
    & $soffice "-env:UserInstallation=$profileUri" --headless --convert-to "docx:MS Word 2007 XML" --outdir $OutputDir $InputHtmlPath | Out-Null

    $srcBase = [System.IO.Path]::GetFileNameWithoutExtension($InputHtmlPath)
    $genPdf = Join-Path $OutputDir "$srcBase.pdf"
    $genDocx = Join-Path $OutputDir "$srcBase.docx"

    $finalPdf = Join-Path $OutputDir "$BaseFileName.pdf"
    $finalDocx = Join-Path $OutputDir "$BaseFileName.docx"

    if ((Test-Path $genPdf) -and ($genPdf -ne $finalPdf)) {
        Move-Item -Path $genPdf -Destination $finalPdf -Force
    }
    if ((Test-Path $genDocx) -and ($genDocx -ne $finalDocx)) {
        Move-Item -Path $genDocx -Destination $finalDocx -Force
    }

    [PSCustomObject]@{
        PdfPath  = $finalPdf
        DocxPath = $finalDocx
        PdfSize  = if (Test-Path $finalPdf) { (Get-Item $finalPdf).Length } else { 0 }
        DocxSize = if (Test-Path $finalDocx) { (Get-Item $finalDocx).Length } else { 0 }
    } | ConvertTo-Json
} finally {
    Remove-Item -Recurse -Force $tempProfile -ErrorAction SilentlyContinue
}
