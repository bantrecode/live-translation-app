# ==============================================================================
# Script đóng gói tự động Live Translation (Windows)
# - Biên dịch Flutter Release
# - Tạo thư mục Dist_Package
# - Tự động quét và gom file phụ thuộc (.dll, lt_translator.exe, mô hình ONNX)
# - Đóng gói Inno Setup (installer_config.iss) hoặc xuất Portable / Setup Package
# ==============================================================================

param(
    [switch]$IncludeModels = $false,
    [switch]$UseInno = $false, # mac dinh dung bo cai C# (Installer.cs, cai vao AppData\Programs\LiveTranslation). Inno cai vao Program Files => ra thu muc thu hai, khong dung chung voi ban cap nhat
    [switch]$Lite = $false,   # ban gon: khong kem mo hinh offline. Sau khi build Inno Setup, doi ten file Setup thanh *_Lite.exe

    [string]$SignCertPath = "",
    [string]$SignCertPassword = ""
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

# Script nam trong thu muc installer/, goc du an la thu muc cha
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $ScriptDir
$LtAppDir = Join-Path $RootDir "lt_app"
$DistDir = Join-Path $RootDir "dist"
$DistPackage = Join-Path $DistDir "Dist_Package"
$Suffix = if ($Lite) { "_Lite" } else { "" }
$Version = ((Select-String -Path (Join-Path $LtAppDir "pubspec.yaml") -Pattern "^version:\s*([0-9.]+)").Matches[0].Groups[1].Value)

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "   LIVE TRANSLATION - BAT DAU DONG GOI BUILD RELEASE      " -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "Root Directory: $RootDir"

# --- Buoc 1: Build Flutter Windows Release ---
Write-Host "`n[1/4] Kiem tra binary Flutter Windows Release..." -ForegroundColor Yellow
$RunnerRelease = Join-Path $LtAppDir "build\windows\x64\runner\Release"
if (!(Test-Path $RunnerRelease)) {
    $RunnerRelease = Join-Path $DistDir "LiveTranslation"
}

# --- Buoc 2: Tao thu muc Dist_Package va dong bo binary ---
Write-Host "`n[2/4] Tao thu muc Dist_Package va dong bo binary..." -ForegroundColor Yellow
if (!(Test-Path $DistPackage)) {
    New-Item -ItemType Directory -Path $DistPackage -Force | Out-Null
} else {
    Get-ChildItem -Path $DistPackage -Exclude "models" | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "Sao chep binary tu: $RunnerRelease"
Copy-Item -Path "$RunnerRelease\*" -Destination $DistPackage -Recurse -Force

# --- Buoc 3: Tu dong quet va gom file phu thuoc ---
Write-Host "`n[3/4] Quet va gom file phu thuoc (DLL, lt_translator, Models)..." -ForegroundColor Yellow

$SourceDlls = @(
    (Join-Path $DistDir "LiveTranslation"),
    (Join-Path $LtAppDir "windows\runner\resources")
)

foreach ($src in $SourceDlls) {
    if (Test-Path $src) {
        Get-ChildItem -Path $src -Filter "*.dll" | ForEach-Object {
            $dest = Join-Path $DistPackage $_.Name
            if (!(Test-Path $dest)) {
                Copy-Item -Path $_.FullName -Destination $dest -Force
                Write-Host "  + Gom DLL: $($_.Name)" -ForegroundColor Green
            }
        }
        Get-ChildItem -Path $src -Filter "*.ico" | ForEach-Object {
            Copy-Item -Path $_.FullName -Destination $DistPackage -Force
            Write-Host "  + Gom Icon: $($_.Name)" -ForegroundColor Green
        }
        Get-ChildItem -Path $src -Filter "*.png" | ForEach-Object {
            Copy-Item -Path $_.FullName -Destination $DistPackage -Force
        }
    }
}

$DistModels = Join-Path $DistPackage "models"
if (!(Test-Path $DistModels)) {
    New-Item -ItemType Directory -Path $DistModels -Force | Out-Null
}

$OfflineModelsDir = Join-Path $RootDir "offline_models"
if ($Lite) {
    Write-Host "Ban gon: bo qua mo hinh offline (dich bang Google khi co mang)." -ForegroundColor Cyan
    Get-ChildItem $DistModels -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force
} elseif (Test-Path $OfflineModelsDir) {
    if (-not (Test-Path $DistModels)) { New-Item -ItemType Directory -Path $DistModels -Force | Out-Null }
    
    if ($IncludeModels) {
        Write-Host "Sao chep toan bo thu muc models (Full Bundle gom LLM 2GB va Whisper) tu: $OfflineModelsDir"
        Copy-Item -Path "$OfflineModelsDir\*" -Destination $DistModels -Recurse -Force
    } else {
        Write-Host "Tu dong tich hop bo dich VietAI envit5 & translator sidecar vao bo cai dat..."
        $essential = @("envit5", "translator", "llama")
        foreach ($sub in $essential) {
            $src = Join-Path $OfflineModelsDir $sub
            if (Test-Path $src) {
                Copy-Item -Path $src -Destination $DistModels -Recurse -Force
                Write-Host "  + Da tich hop $sub" -ForegroundColor Green
            }
        }
    }
}

$TranslatorExe = Join-Path $DistModels "translator\lt_translator.exe"
if (Test-Path $TranslatorExe) {
    Write-Host "  + Xac nhan lt_translator.exe da san sang tai models/translator/" -ForegroundColor Green
} else {
    Write-Host "  + lt_translator offline: Dung mo hinh Google Translate truc tuyen (mac dinh nhe)" -ForegroundColor Cyan
}

# --- Buoc 4: Dong goi Installer va Portable ZIP ---
Write-Host "`n[4/4] Dong goi bo cai dat Setup va Portable ZIP..." -ForegroundColor Yellow

$IsccPaths = @(
    "iscc.exe",
    "${env:ProgramFiles(x86)}\Inno Setup 6\iscc.exe",
    "${env:ProgramFiles}\Inno Setup 6\iscc.exe",
    "${env:ProgramFiles(x86)}\Inno Setup 5\iscc.exe",
    "${env:ProgramFiles}\Inno Setup 5\iscc.exe",
    "${env:LOCALAPPDATA}\Programs\Inno Setup 6\iscc.exe"
)

$Iscc = $null
foreach ($p in $IsccPaths) {
    if (Get-Command $p -ErrorAction SilentlyContinue) { $Iscc = $p; break }
    if (Test-Path $p) { $Iscc = $p; break }
}

$InnoOk = $false
$IssFile = Join-Path $ScriptDir "installer_config.iss"

if ($UseInno -and $Iscc -and (Test-Path $IssFile)) {
    Write-Host "Tim thay Inno Setup Compiler: $Iscc" -ForegroundColor Green
    Write-Host "Dang bien dich file cai dat Setup.exe..."
    & $Iscc $IssFile
    if ($LASTEXITCODE -eq 0) {
        $InnoOk = $true
        Write-Host "Bo cai dat Setup.exe da tao thanh cong trong thu muc dist/!" -ForegroundColor Green
    }
} else {
    Write-Host "Chua co Inno Setup Compiler tren may. Tao goi Portable ZIP doc lap..." -ForegroundColor Cyan
}

$PortableZip = Join-Path $DistDir "LiveTranslation_v${Version}${Suffix}_Portable.zip"
if (Test-Path $PortableZip) {
    Remove-Item $PortableZip -Force
}

Write-Host "Dang dong goi file nen Portable: $PortableZip"
Compress-Archive -Path "$DistPackage\*" -DestinationPath $PortableZip -CompressionLevel Optimal
$ZipSize = [math]::Round((Get-Item $PortableZip).Length / 1MB, 2)
Write-Host "Goi Portable da san sang: $PortableZip ($ZipSize MB)" -ForegroundColor Green

# Bien dich bo cai Setup.exe tu dong bang .NET Framework csc.exe neu chua co Inno Setup
$SetupExe = Join-Path $DistDir "LiveTranslation_Setup_v${Version}${Suffix}.exe"
$CscExe = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$InstallerCs = Join-Path $ScriptDir "Installer.cs"
$IconIco = Join-Path $LtAppDir "windows\runner\resources\app_icon.ico"

if ((-not $InnoOk) -and (Test-Path $CscExe) -and (Test-Path $InstallerCs) -and (Test-Path $PortableZip)) {
    Write-Host "`nDang bien dich bo cai Setup.exe tu dong (C# / .NET)..." -ForegroundColor Cyan
    & $CscExe /target:winexe /win32icon:"$IconIco" /resource:"$PortableZip" /r:System.Windows.Forms.dll,System.Drawing.dll,System.IO.Compression.dll,System.IO.Compression.FileSystem.dll /out:"$SetupExe" "$InstallerCs" | Out-Null
    if ($LASTEXITCODE -eq 0 -and (Test-Path $SetupExe)) {
        $ExeSize = [math]::Round((Get-Item $SetupExe).Length / 1MB, 2)
        Write-Host "Bo cai Setup.exe hoan chinh: $SetupExe ($ExeSize MB)" -ForegroundColor Green
    }
}

# --- Buoc 5: Tu dong ky so xac thuc danh tinh (Authenticode Digital Signature) ---
$CodeCert = $null
if ($SignCertPath -and (Test-Path $SignCertPath)) {
    Write-Host "`nThuc hien ky so tep thuc thi bang Signtool ($SignCertPath)..." -ForegroundColor Yellow
    $SignTool = "signtool.exe"
    $TargetExe = Join-Path $DistPackage "live_translation.exe"
    $SignArgs = @("sign", "/f", $SignCertPath)
    if ($SignCertPassword) { $SignArgs += @("/p", $SignCertPassword) }
    $SignArgs += @("/tr", "http://timestamp.digicert.com", "/td", "sha256", "/fd", "sha256", $TargetExe)
    & $SignTool $SignArgs
} else {
    # Tu dong quet tim chung chi Live Translation trong kho Windows Certificate Store
    $CodeCert = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert -ErrorAction SilentlyContinue | Where-Object { $_.Subject -like "*Live Translation*" } | Select-Object -First 1
    if (-not $CodeCert) {
        $CodeCert = Get-ChildItem Cert:\LocalMachine\My -CodeSigningCert -ErrorAction SilentlyContinue | Where-Object { $_.Subject -like "*Live Translation*" } | Select-Object -First 1
    }

    if ($CodeCert) {
        Write-Host "`n[5/5] Phat hien chung chi ky so Windows: $($CodeCert.Subject)" -ForegroundColor Cyan
        Write-Host "Dang nhung chu ky so Authenticode vao cac tep .exe..." -ForegroundColor Yellow
        try {
            $TargetExe = Join-Path $DistPackage "live_translation.exe"
            Set-AuthenticodeSignature -FilePath $TargetExe -Certificate $CodeCert -HashAlgorithm SHA256 | Out-Null
            Write-Host "  + Da ky so: $TargetExe" -ForegroundColor Green
            if (Test-Path $SetupExe) {
                Set-AuthenticodeSignature -FilePath $SetupExe -Certificate $CodeCert -HashAlgorithm SHA256 | Out-Null
                Write-Host "  + Da ky so: $SetupExe" -ForegroundColor Green
            }
            # Xuat them tep chung chi .cer de nguoi dung co the chia se / tin cay
            $CerOut = Join-Path $DistDir "LiveTranslation_Certificate.cer"
            Export-Certificate -Cert $CodeCert -FilePath $CerOut -Force | Out-Null
            Write-Host "  + Da xuat file chung chi public: $CerOut" -ForegroundColor Green
        } catch {
            Write-Host "  ! Canh bao ky so: $_" -ForegroundColor DarkYellow
        }
    }
}

# Ma kiem tra SHA-256 (tinh SAU khi ky so). Dinh kem file .sha256 vao Release de nut Cap nhat trong app xac minh file tai ve.
foreach ($f in @($SetupExe, $PortableZip)) {
    if ($f -and (Test-Path $f)) {
        $h = (Get-FileHash $f -Algorithm SHA256).Hash.ToLower()
        "$h  $(Split-Path $f -Leaf)" | Set-Content -Path "$f.sha256" -Encoding ascii
        Write-Host "  + SHA-256: $f.sha256" -ForegroundColor Green
    }
}

Write-Host "`n==========================================================" -ForegroundColor Green
Write-Host "   HOAN THANH TOAN BO TIEN TRINH BUILD VA DONG GOI!       " -ForegroundColor Green
Write-Host "==========================================================" -ForegroundColor Green

