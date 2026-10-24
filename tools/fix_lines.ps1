$files = @(
    "D:\live translation app\NHAT_KY.md"
)
foreach ($f in $files) {
    if (Test-Path $f) {
        $text = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8)
        $text = $text.Replace("`r`n", "`n")
        [System.IO.File]::WriteAllText($f, $text, [System.Text.Encoding]::UTF8)
        Write-Host "$f normalized to LF"
    }
}
