$ErrorActionPreference = "Stop"

$AndroidHome = "D:\dev\android-sdk"
$Adb = "$AndroidHome\platform-tools\adb.exe"
$Emulator = "$AndroidHome\emulator\emulator.exe"

Write-Host "Khoi dong may ao..." -ForegroundColor Cyan
Start-Process -FilePath $Emulator -ArgumentList "-avd Pixel_API_34 -no-window -no-audio -no-boot-anim -gpu swiftshader_indirect"

& $Adb wait-for-device

Write-Host "Cho boot..." -ForegroundColor Cyan
for ($i = 0; $i -lt 40; $i++) {
    $res = & $Adb shell getprop sys.boot_completed
    if ($res -match "1") { break }
    Start-Sleep -Seconds 2
}

Write-Host "Cai APK moi..." -ForegroundColor Cyan
& $Adb install -r -d "D:\live translation app\dist\LiveTranslation_v1.0.0.apk"

Write-Host "Mo app..." -ForegroundColor Cyan
& $Adb shell am start -n com.example.live_translation/.MainActivity
Start-Sleep -Seconds 5

# Chup anh man hinh Trang chu / Truc tiep
$outLiveImg = "D:\live translation app\dist\verified_live.png"
Write-Host "Chup anh man hinh Truc tiep: $outLiveImg..." -ForegroundColor Green
& $Adb exec-out screencap -p > $outLiveImg

# Tap vao tab Cai dat (icon thu 3 o NavigationBar phia duoi)
# Lay kich thuoc man hinh
$wmSize = & $Adb shell wm size
Write-Host "Man hinh: $wmSize"
# Tinh toa do tab Cai dat (x = 83% width, y = 96% height)
if ($wmSize -match "(\d+)x(\d+)") {
    $w = [int]$matches[1]
    $h = [int]$matches[2]
    $tapX = [int]($w * 0.83)
    $tapY = [int]($h * 0.96)
    Write-Host "Tap tab Cai dat tai ($tapX, $tapY)..." -ForegroundColor Yellow
    & $Adb shell input tap $tapX $tapY
    Start-Sleep -Seconds 2
}

# Chup anh man hinh
$outImg = "D:\live translation app\dist\verified_settings.png"
Write-Host "Chup anh man hinh: $outImg..." -ForegroundColor Green
& $Adb exec-out screencap -p > $outImg

# Tat emulator
& $Adb emu kill

Write-Host "XONG KIEM TRA!" -ForegroundColor Green

