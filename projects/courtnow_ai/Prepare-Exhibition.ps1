$ErrorActionPreference = 'Stop'
$rootDir = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$flutter = Join-Path $rootDir 'flutter\bin\flutter.bat'
$git = Get-Command git.exe -ErrorAction SilentlyContinue
if (-not $git) {
    $desktopGit = Get-ChildItem "$env:LOCALAPPDATA\GitHubDesktop\app-*\resources\app\git\cmd\git.exe" -ErrorAction SilentlyContinue | Select-Object -Last 1
    if ($desktopGit) { $env:PATH = $desktopGit.DirectoryName + ';' + $env:PATH }
}
foreach ($app in 'courtnow_display','courtnow_kiosk') {
    Push-Location (Join-Path $rootDir "projects\$app")
    try {
        & $flutter pub get --offline
        if ($LASTEXITCODE -ne 0) { throw 'Cached Flutter packages missing. Run flutter pub get while online first.' }
        & $flutter build web --no-pub --no-web-resources-cdn --dart-define=COURTNOW_API_URL=http://127.0.0.1:8000
        if ($LASTEXITCODE -ne 0) { throw "$app web build failed" }
    } finally { Pop-Location }
}
Push-Location (Join-Path $rootDir 'projects\courtnow_camera')
try {
    & $flutter build apk --release --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Camera APK build failed. See EXHIBITION_DAY.md.' }
} finally { Pop-Location }
Write-Host 'Offline web builds and camera release APK prepared. No operational DB records were modified.'
