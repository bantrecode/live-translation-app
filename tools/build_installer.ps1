# Builds the Windows release installer and portable zip archive.
#
# Usage:
#   .\tools\build_installer.ps1                      # Generates portable zip of the application (~50MB)
#   .\tools\build_installer.ps1 -IncludeModels       # Generates full bundle with 4GB offline models
#   .\tools\build_installer.ps1 -SignCertificate "C:\cert.pfx" -SignPassword "pass"

param(
    [string]$DistDir = "$PSScriptRoot/../dist/LiveTranslation",
    [string]$OutDir = "$PSScriptRoot/../dist",
    [switch]$IncludeModels,
    [string]$SignCertificate = "",
    [string]$SignPassword = ""
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

Write-Host "=== 1. Checking Windows distribution files in $DistDir ===" -ForegroundColor Cyan
if (-not (Test-Path "$DistDir/live_translation.exe")) {
    Write-Host "Release binary not found. Running package_windows.ps1 first..." -ForegroundColor Yellow
    & "$PSScriptRoot/package_windows.ps1"
}

# Optional code signing
if ($SignCertificate -and (Test-Path $SignCertificate)) {
    Write-Host "=== Code Signing exe and DLLs ===" -ForegroundColor Cyan
    $signtool = (Get-ChildItem -Path "C:\Program Files (x86)\Windows Kits" -Filter "signtool.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1).FullName
    if ($signtool) {
        Write-Host "Signing with: $signtool"
        & $signtool sign /f $SignCertificate /p $SignPassword /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 "$DistDir/live_translation.exe"
    } else {
        Write-Warning "signtool.exe not found in Windows Kits. Skipping signing."
    }
}

# Inno Setup compilation if iscc.exe is available
Write-Host "=== 2. Building Setup Installer / Portable Package ===" -ForegroundColor Cyan
$innoPaths = @(
    "C:\Program Files (x86)\Inno Setup 6\iscc.exe",
    "C:\Program Files\Inno Setup 6\iscc.exe",
    (Get-Command iscc.exe -ErrorAction SilentlyContinue).Source
)
$iscc = $innoPaths | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1

if ($iscc) {
    Write-Host "Compiling Inno Setup installer using: $iscc" -ForegroundColor Green
    & $iscc "$PSScriptRoot/installer.iss"
    Write-Host "Installer built successfully: $OutDir/LiveTranslation_Setup_v1.0.0.exe" -ForegroundColor Green
} else {
    Write-Host "Inno Setup compiler (iscc.exe) not detected. Creating portable ZIP package..." -ForegroundColor Yellow
    $zipName = if ($IncludeModels) { "LiveTranslation_v1.0.0_Full_WithModels.zip" } else { "LiveTranslation_v1.0.0_Portable.zip" }
    $zipPath = Join-Path $OutDir $zipName
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

    $stagingDir = Join-Path $env:TEMP "LiveTranslation_Staging"
    if (Test-Path $stagingDir) { Remove-Item $stagingDir -Recurse -Force }
    New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null

    # Copy files
    if ($IncludeModels) {
        Copy-Item -Path "$DistDir\*" -Destination $stagingDir -Recurse -Force
    } else {
        # Copy everything except the 4GB models folder
        Get-ChildItem -Path $DistDir | Where-Object { $_.Name -ne "models" } | Copy-Item -Destination $stagingDir -Recurse -Force
    }

    Compress-Archive -Path "$stagingDir\*" -DestinationPath $zipPath -Force
    Remove-Item $stagingDir -Recurse -Force -ErrorAction SilentlyContinue

    $sizeMb = [math]::Round((Get-Item $zipPath).Length / 1MB, 2)
    Write-Host "Portable package created: $zipPath ($sizeMb MB)" -ForegroundColor Green
}

Write-Host "=== Build Completed ===" -ForegroundColor Cyan

