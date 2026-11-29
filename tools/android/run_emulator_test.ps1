# ==============================================================================
# Script khởi động máy ảo và kiểm thử trực tiếp Live Translation
# ==============================================================================

$ErrorActionPreference = "Stop"

$AndroidHome = "D:\dev\android-sdk"
$Adb = "$AndroidHome\platform-tools\adb.exe"
$Emulator = "$AndroidHome\emulator\emulator.exe"

Write-Host "=== 1. KIEM TRA TIEN TRINH EMULATOR HIEN CO ===" -ForegroundColor Cyan
$existing = & $Adb devices | Select-String -Pattern "emulator"
if (!$existing) {
    Write-Host "Khoi dong may ao 'Pixel_API_34'..." -ForegroundColor Yellow
    # Khoi chay emulator trong background
    Start-Process -FilePath $Emulator -ArgumentList "-avd Pixel_API_34 -no-snapshot-load -no-boot-anim -gpu auto"
}

Write-Host "Dang cho may ao ket noi ADB..." -ForegroundColor Cyan
& $Adb wait-for-device

Write-Host "Dang cho he dieu hanh Android boot hoan tat..." -ForegroundColor Cyan
$booted = $false
for ($i = 0; $i -lt 60; $i++) {
    $res = & $Adb shell getprop sys.boot_completed
    if ($res -match "1") {
        $booted = $true
        break
    }
    Start-Sleep -Seconds 3
}

if (!$booted) {
    Write-Error "May ao khong the hoan tat boot trong thoi gian quy dinh!"
    exit 1
}

Write-Host "`nMay ao Android 14 da khoi dong thanh cong!" -ForegroundColor Green

# 2. Xoa app cu neu co va cai dat APK moi
$ApkPath = "D:\live translation app\dist\LiveTranslation_v1.0.0.apk"
Write-Host "Dang cai dat APK: $ApkPath vao may ao..." -ForegroundColor Yellow
& $Adb install -r -d $ApkPath

# 3. Xoa logcat cu va bat dau log
& $Adb logcat -c

# 4. Khoi chay ung dung
Write-Host "`nDang mo Live Translation tren may ao..." -ForegroundColor Cyan
& $Adb shell am start -n com.example.live_translation/.MainActivity

Start-Sleep -Seconds 4

# 5. Kiem tra xem tien trinh co dang chay khong
$pidCheck = & $Adb shell pidof com.example.live_translation
if ($pidCheck) {
    Write-Host "`n>>> UNG DUNG DANG CHAY THANH CONG! PID: $pidCheck <<<" -ForegroundColor Green
} else {
    Write-Host "`n>>> CANH BAO: APP KHONG CON CHAY! <<<" -ForegroundColor Red
}

# 6. Trich xuat log Flutter / Crash neu co
Write-Host "`n=== TRICH XUAT LOGCAT FLUTTER & CRASH ===" -ForegroundColor Yellow
& $Adb logcat -d -s flutter:V AndroidRuntime:E FATAL:E DEBUG:E

