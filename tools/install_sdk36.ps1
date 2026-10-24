$JavaHome = "D:\dev\jdk-17\jdk-17.0.12+7"
$AndroidHome = "D:\dev\android-sdk"

[Environment]::SetEnvironmentVariable("JAVA_HOME", $JavaHome, "User")
[Environment]::SetEnvironmentVariable("ANDROID_HOME", $AndroidHome, "User")
[Environment]::SetEnvironmentVariable("ANDROID_SDK_ROOT", $AndroidHome, "User")

# Update Path for User
$currentPath = [Environment]::GetEnvironmentVariable("Path", "User")
$newEntries = @(
    "$JavaHome\bin",
    "$AndroidHome\platform-tools",
    "$AndroidHome\cmdline-tools\latest\bin"
)
foreach ($entry in $newEntries) {
    if ($currentPath -notmatch [regex]::Escape($entry)) {
        $currentPath = "$entry;$currentPath"
    }
}
[Environment]::SetEnvironmentVariable("Path", $currentPath, "User")

Write-Host "Environment variables set persistently!" -ForegroundColor Green

# Set in current session as well
$env:JAVA_HOME = $JavaHome
$env:ANDROID_HOME = $AndroidHome
$env:ANDROID_SDK_ROOT = $AndroidHome
$env:PATH = "$JavaHome\bin;$AndroidHome\platform-tools;$AndroidHome\cmdline-tools\latest\bin;$env:PATH"

# Run sdkmanager to install platforms;android-36 and build-tools
$sdkManager = "$AndroidHome\cmdline-tools\latest\bin\sdkmanager.bat"
$acceptInput = "y`ny`ny`ny`ny`ny`n"
$acceptInput | & $sdkManager "--licenses" "--sdk_root=$AndroidHome" | Out-Null

Write-Host "Installing platforms;android-36 and build-tools;36.0.0 and build-tools;28.0.3..."
& $sdkManager "--sdk_root=$AndroidHome" "platforms;android-36" "build-tools;36.0.0" "build-tools;28.0.3"

# Doctor check
& flutter doctor

