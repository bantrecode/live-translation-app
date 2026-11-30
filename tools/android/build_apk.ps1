# ==============================================================================
# Script biên dịch Android APK Release cho Live Translation
# ==============================================================================

$ErrorActionPreference = "Stop"

$JavaHome = "D:\dev\jdk-17\jdk-17.0.12+7"
$AndroidHome = "D:\dev\android-sdk"
$FlutterBin = "D:\dev\flutter\bin"

$env:JAVA_HOME = $JavaHome
$env:ANDROID_HOME = $AndroidHome
$env:ANDROID_SDK_ROOT = $AndroidHome
$env:PATH = "$FlutterBin;$JavaHome\bin;$AndroidHome\platform-tools;$AndroidHome\cmdline-tools\latest\bin;$env:PATH"

Write-Host "=== KIEM TRA MOI TRUONG ANDROID ===" -ForegroundColor Cyan
Write-Host "JAVA_HOME: $env:JAVA_HOME"
Write-Host "ANDROID_HOME: $env:ANDROID_HOME"
Write-Host "FLUTTER: $FlutterBin"

$LtAppDir = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "lt_app"
Set-Location $LtAppDir
# phien ban lay tu pubspec.yaml (vi du 1.4.0)
$Version = ((Select-String -Path (Join-Path $LtAppDir "pubspec.yaml") -Pattern "^version:\s*([0-9.]+)").Matches[0].Groups[1].Value)

Write-Host "`n=== BAT DAU BIEN DICH FLUTTER BUILD APK RELEASE (UNIVERSAL) ===" -ForegroundColor Yellow
& "$FlutterBin\flutter.bat" build apk --release
if ($LASTEXITCODE -ne 0) {
    Write-Error "Biên dịch Universal APK thất bại!"
    exit 1
}

$DistDir = Join-Path (Split-Path -Parent $LtAppDir) "dist"
if (!(Test-Path $DistDir)) { New-Item -ItemType Directory -Path $DistDir -Force | Out-Null }

$ApkFile = Join-Path $LtAppDir "build\app\outputs\flutter-apk\app-release.apk"
if (Test-Path $ApkFile) {
    $DestApk = Join-Path $DistDir "LiveTranslation_v${Version}.apk"
    Copy-Item $ApkFile $DestApk -Force
    $ApkSize = [math]::Round((Get-Item $DestApk).Length / 1MB, 2)
    Write-Host "`n==========================================================" -ForegroundColor Green
    Write-Host "   BIEN DICH UNIVERSAL APK THANH CONG: $DestApk ($ApkSize MB)" -ForegroundColor Green
    Write-Host "==========================================================" -ForegroundColor Green
} else {
    Write-Error "Khong tim thay file Universal APK sau khi build!"
}

Write-Host "`n=== BAT DAU BIEN DICH FLUTTER BUILD APK RELEASE (SPLIT-PER-ABI CHO DI DONG GỌN NHẸ) ===" -ForegroundColor Yellow
& "$FlutterBin\flutter.bat" build apk --release --split-per-abi
if ($LASTEXITCODE -ne 0) {
    Write-Error "Biên dịch Split APK thất bại!"
    exit 1
}

$Arm64Apk = Join-Path $LtAppDir "build\app\outputs\flutter-apk\app-arm64-v8a-release.apk"
if (Test-Path $Arm64Apk) {
    $DestArm64 = Join-Path $DistDir "LiveTranslation_v${Version}_arm64-v8a.apk"
    Copy-Item $Arm64Apk $DestArm64 -Force
    $Arm64Size = [math]::Round((Get-Item $DestArm64).Length / 1MB, 2)
    Write-Host "   + Ban ARM64-v8a (dien thoai hien dai): $DestArm64 ($Arm64Size MB)" -ForegroundColor Green
}

$Armv7Apk = Join-Path $LtAppDir "build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk"
if (Test-Path $Armv7Apk) {
    $DestArmv7 = Join-Path $DistDir "LiveTranslation_v${Version}_armeabi-v7a.apk"
    Copy-Item $Armv7Apk $DestArmv7 -Force
    $Armv7Size = [math]::Round((Get-Item $DestArmv7).Length / 1MB, 2)
    Write-Host "   + Ban ARMv7 (dien thoai cu): $DestArmv7 ($Armv7Size MB)" -ForegroundColor Green
}

foreach ($f in Get-ChildItem $DistDir -Filter "LiveTranslation_v${Version}*.apk") {
    $h = (Get-FileHash $f.FullName -Algorithm SHA256).Hash.ToLower()
    "$h  $($f.Name)" | Set-Content -Path "$($f.FullName).sha256" -Encoding ascii
}

Write-Host "`nHOAN TAT DONG GOI ANDROID RELEASE THANH CONG!" -ForegroundColor Cyan
