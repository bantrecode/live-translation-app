# ==============================================================================
# Script biên dịch Android APK Release cho Live Translation
# ==============================================================================

$ErrorActionPreference = "Stop"

$JavaHome = "D:\dev\jdk-17\jdk-17.0.12+7"
$AndroidHome = "D:\dev\android-sdk"

$env:JAVA_HOME = $JavaHome
$env:ANDROID_HOME = $AndroidHome
$env:ANDROID_SDK_ROOT = $AndroidHome
$env:PATH = "$JavaHome\bin;$AndroidHome\platform-tools;$AndroidHome\cmdline-tools\latest\bin;$env:PATH"

Write-Host "=== KIEM TRA MOI TRUONG ANDROID ===" -ForegroundColor Cyan
Write-Host "JAVA_HOME: $env:JAVA_HOME"
Write-Host "ANDROID_HOME: $env:ANDROID_HOME"

$LtAppDir = "D:\live translation app\lt_app"
Set-Location $LtAppDir

Write-Host "`n=== BAT DAU BIEN DICH FLUTTER BUILD APK RELEASE ===" -ForegroundColor Yellow
flutter build apk --release

$ApkFile = Join-Path $LtAppDir "build\app\outputs\flutter-apk\app-release.apk"
if (Test-Path $ApkFile) {
    $DistDir = "D:\live translation app\dist"
    if (!(Test-Path $DistDir)) { New-Item -ItemType Directory -Path $DistDir -Force | Out-Null }
    $DestApk = Join-Path $DistDir "LiveTranslation_v1.0.0.apk"
    Copy-Item $ApkFile $DestApk -Force
    $ApkSize = [math]::Round((Get-Item $DestApk).Length / 1MB, 2)
    Write-Host "`n==========================================================" -ForegroundColor Green
    Write-Host "   BIEN DICH APK THANH CONG: $DestApk ($ApkSize MB)" -ForegroundColor Green
    Write-Host "==========================================================" -ForegroundColor Green
} else {
    Write-Error "Khong tim thay file APK sau khi build!"
}

