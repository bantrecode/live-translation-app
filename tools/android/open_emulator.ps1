# ==============================================================================
# Khởi chạy máy ảo Android với cửa sổ hiển thị trực tiếp cho người dùng
# ==============================================================================

$AndroidHome = "D:\dev\android-sdk"
$Adb = "$AndroidHome\platform-tools\adb.exe"
$Emulator = "$AndroidHome\emulator\emulator.exe"

Write-Host "Dang khoi chay cua so May ao Android tren man hinh..." -ForegroundColor Cyan
Start-Process -FilePath $Emulator -ArgumentList "-avd Pixel_API_34 -netdelay none -netspeed full"

Write-Host "Dang cho ket noi ADB..." -ForegroundColor Cyan
& $Adb wait-for-device

Write-Host "Dang cho boot hoan tat..." -ForegroundColor Cyan
for ($i = 0; $i -lt 60; $i++) {
    $res = & $Adb shell getprop sys.boot_completed
    if ($res -match "1") { break }
    Start-Sleep -Seconds 3
}

Write-Host "Cai dat va mo app Live Translation tren may ao..." -ForegroundColor Green
& $Adb install -r -d "D:\live translation app\dist\LiveTranslation_v1.0.0.apk"
& $Adb shell am start -n com.example.live_translation/.MainActivity

Write-Host "`nCua so may ao da mo tren man hinh va app da san sang su dung!" -ForegroundColor Green

