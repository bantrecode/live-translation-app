# ==============================================================================
# Script cài đặt Android Emulator & System Image (Android 14 x86_64)
# ==============================================================================

$ErrorActionPreference = "Stop"

$JavaHome = "D:\dev\jdk-17\jdk-17.0.12+7"
$AndroidHome = "D:\dev\android-sdk"

$env:JAVA_HOME = $JavaHome
$env:ANDROID_HOME = $AndroidHome
$env:ANDROID_SDK_ROOT = $AndroidHome
$env:PATH = "$JavaHome\bin;$AndroidHome\platform-tools;$AndroidHome\cmdline-tools\latest\bin;$AndroidHome\emulator;$env:PATH"

Write-Host "=== DANG CAI DAT ANDROID EMULATOR & SYSTEM IMAGE ===" -ForegroundColor Cyan

$SdkManager = "$AndroidHome\cmdline-tools\latest\bin\sdkmanager.bat"

# 1. Cai dat emulator va system image Android 34 Google APIs
Write-Host "Dang tai va cai dat 'emulator' va 'system-images;android-34;google_apis;x86_64'..." -ForegroundColor Yellow
$process = Start-Process -FilePath $SdkManager -ArgumentList '--install "emulator" "system-images;android-34;google_apis;x86_64"' -NoNewWindow -PassThru -Wait

if ($process.ExitCode -ne 0) {
    Write-Error "Cai dat qua sdkmanager that bai voi ma thoat: $($process.ExitCode)"
    exit 1
}

Write-Host "`nCai dat Emulator & System Image thanh cong!" -ForegroundColor Green

# 2. Tao AVD mang ten 'Pixel_API_34'
$AvdManager = "$AndroidHome\cmdline-tools\latest\bin\avdmanager.bat"
Write-Host "Dang tao may ao AVD 'Pixel_API_34'..." -ForegroundColor Cyan

# Echo 'no' vao prompt custom hardware profile
"no" | & $AvdManager create avd -n "Pixel_API_34" -k "system-images;android-34;google_apis;x86_64" --force

Write-Host "`n=== TAO MAY AO THANH CONG! ===" -ForegroundColor Green
& $AvdManager list avd

