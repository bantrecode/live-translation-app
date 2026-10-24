# ==============================================================================
# Setup Portable Android SDK & JDK 17 for Flutter
# - Downloads OpenJDK 17 to D:\dev\jdk-17
# - Downloads Android Command-line Tools to D:\dev\android-sdk
# - Installs platform-tools, platforms;android-34, build-tools;34.0.0
# - Configures Flutter & accepts Android licenses
# ==============================================================================

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$DevDir = "D:\dev"
if (!(Test-Path $DevDir)) {
    New-Item -ItemType Directory -Path $DevDir -Force | Out-Null
}

$JdkDir = Join-Path $DevDir "jdk-17"
$AndroidSdkDir = Join-Path $DevDir "android-sdk"
$CmdlineToolsDir = Join-Path $AndroidSdkDir "cmdline-tools\latest"

# 1. Download & Extract JDK 17
Write-Host "=== 1/5: Cai dat Portable OpenJDK 17 ===" -ForegroundColor Cyan
$JdkZip = Join-Path $DevDir "jdk17.zip"
$FoundJava = Get-ChildItem -Path $JdkDir -Filter "java.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1

if (-not $FoundJava) {
    Write-Host "Dang tai OpenJDK 17 tu Microsoft CDN..."
    & curl.exe -L -o $JdkZip "https://aka.ms/download-jdk/microsoft-jdk-17.0.12-windows-x64.zip"
    Write-Host "Giai nen OpenJDK 17 vao $JdkDir..."
    if (Test-Path $JdkDir) { Remove-Item $JdkDir -Recurse -Force }
    New-Item -ItemType Directory -Path $JdkDir -Force | Out-Null
    Expand-Archive -Path $JdkZip -DestinationPath $JdkDir -Force
    Remove-Item $JdkZip -Force
    $FoundJava = Get-ChildItem -Path $JdkDir -Filter "java.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
}

$JavaHome = Split-Path -Parent (Split-Path -Parent $FoundJava.FullName)
Write-Host "JAVA_HOME san sang: $JavaHome" -ForegroundColor Green
$env:JAVA_HOME = $JavaHome
$env:PATH = "$JavaHome\bin;$env:PATH"

# 2. Download & Extract Android Command-line Tools
Write-Host "`n=== 2/5: Cai dat Android Command-line Tools ===" -ForegroundColor Cyan
$CmdlineZip = Join-Path $DevDir "cmdline-tools.zip"
$SdkManager = Join-Path $CmdlineToolsDir "bin\sdkmanager.bat"

if (-not (Test-Path $SdkManager)) {
    Write-Host "Dang tai Android Command-line Tools tu Google..."
    & curl.exe -L -o $CmdlineZip "https://dl.google.com/android/repository/commandlinetools-win-11076708_latest.zip"
    Write-Host "Giai nen Command-line Tools vao $CmdlineToolsDir..."
    $TempExtract = Join-Path $DevDir "cmdline_temp"
    if (Test-Path $TempExtract) { Remove-Item $TempExtract -Recurse -Force }
    Expand-Archive -Path $CmdlineZip -DestinationPath $TempExtract -Force
    
    if (!(Test-Path (Split-Path -Parent $CmdlineToolsDir))) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $CmdlineToolsDir) -Force | Out-Null
    }
    if (Test-Path $CmdlineToolsDir) { Remove-Item $CmdlineToolsDir -Recurse -Force }
    Move-Item -Path "$TempExtract\cmdline-tools" -Destination $CmdlineToolsDir -Force
    Remove-Item $TempExtract -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item $CmdlineZip -Force
}

Write-Host "sdkmanager.bat san sang: $SdkManager" -ForegroundColor Green
$env:ANDROID_HOME = $AndroidSdkDir

# 3. Accept Licenses & Install Android 34 SDK + Build-tools
Write-Host "`n=== 3/5: Cai dat Platform-tools, SDK Android 34, Build-tools ===" -ForegroundColor Cyan
# Auto-accept licenses
$AcceptLicensesInput = "y`ny`ny`ny`ny`ny`ny`ny`n"
$AcceptLicensesInput | & $SdkManager "--licenses" "--sdk_root=$AndroidSdkDir" | Out-Null

Write-Host "Dang tai va cai dat Android 34 (co the mat 1-2 phut)..."
& $SdkManager "--sdk_root=$AndroidSdkDir" "platform-tools" "platforms;android-34" "build-tools;34.0.0"

# 4. Configure Flutter
Write-Host "`n=== 4/5: Cau hinh Flutter Android SDK & JDK ===" -ForegroundColor Cyan
& flutter config --android-sdk "$AndroidSdkDir"
& flutter config --jdk-dir "$JavaHome"

Write-Host "Dong y giay phep Flutter Android..."
$AcceptLicensesInput | & flutter doctor --android-licenses | Out-Null

# 5. Verify Flutter Doctor
Write-Host "`n=== 5/5: Kiem tra trang thai Flutter Doctor ===" -ForegroundColor Cyan
& flutter doctor

Write-Host "`n==========================================================" -ForegroundColor Green
Write-Host "   DA HOAN TAT CAI DAT ANDROID SDK & JDK 17 CHO FLUTTER! " -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Green

