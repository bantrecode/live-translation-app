# Builds the Windows app and assembles a ready-to-run folder with the offline models next to the exe.
#
#   ./tools/package_windows.ps1                       # uses ./offline_models (see tools/prepare_models.py)
#   ./tools/package_windows.ps1 -Models D:/my_models -Out D:/LiveTranslation
#   ./tools/package_windows.ps1 -NoModels             # app only (models are downloaded on first use)
#
# The app looks for models in <exe folder>\models first, so the result works without internet.
param(
    [string]$Models = "$PSScriptRoot/../offline_models",
    [string]$Out = "$PSScriptRoot/../dist/LiveTranslation",
    [switch]$NoModels
)
$ErrorActionPreference = "Stop"
$app = Join-Path $PSScriptRoot "../lt_app"

Push-Location $app
flutter build windows --release --no-tree-shake-icons
Pop-Location

if (Test-Path $Out) { Remove-Item $Out -Recurse -Force }
New-Item -ItemType Directory -Force $Out | Out-Null
Copy-Item "$app/build/windows/x64/runner/Release/*" $Out -Recurse

if (-not $NoModels) {
    if (-not (Test-Path $Models)) { throw "Models folder not found: $Models. Run: python tools/prepare_models.py" }
    Copy-Item $Models (Join-Path $Out "models") -Recurse
}
$size = [math]::Round((Get-ChildItem $Out -Recurse | Measure-Object Length -Sum).Sum / 1GB, 2)
Write-Host "Done: $Out ($size GB). Run live_translation.exe"
