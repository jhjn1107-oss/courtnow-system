param([switch]$NoBrowser, [switch]$WebOnly)
$ErrorActionPreference = 'Stop'
$aiDir = $PSScriptRoot
$rootDir = Split-Path (Split-Path $aiDir -Parent) -Parent
$python = Join-Path $aiDir '.venv-win\Scripts\python.exe'
$runtimeDir = Join-Path $rootDir 'downloads\exhibition'
New-Item -ItemType Directory -Path $runtimeDir -Force | Out-Null
$service = Get-Service -Name postgresql-x64-18 -ErrorAction Stop
if ($service.Status -ne 'Running') {
    Write-Host 'Starting PostgreSQL. Approve the Windows administrator prompt if shown.'
    $elevated = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -PassThru -Wait -ArgumentList '-NoProfile -Command "Start-Service -Name postgresql-x64-18 -ErrorAction Stop"'
    if ((Get-Service postgresql-x64-18).Status -ne 'Running') { throw 'PostgreSQL is stopped. Check Windows service startup permissions.' }
}
if (-not (Test-Path -LiteralPath $python)) { throw 'Missing .venv-win Python. See EXHIBITION_DAY.md.' }
if (-not $NoBrowser) {
    $chromeCandidates = @(
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
        (Join-Path $env:LOCALAPPDATA 'Google\Chrome\Application\chrome.exe')
    )
    $chrome = $chromeCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $chrome) { throw 'Google Chrome was not found. Install Chrome to open the display and kiosk.' }
    & $python -B (Join-Path $aiDir 'reset_web_session.py')
    if ($LASTEXITCODE -ne 0) { throw 'Reservation reset failed; web session was not opened.' }
}
$statePath = Join-Path $runtimeDir 'state.json'
$alive = $false
if (Test-Path -LiteralPath $statePath) {
    try {
        $state = Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json
        $ownerProcess = Get-CimInstance Win32_Process -Filter "ProcessId=$($state.pid)"
        $alive = $ownerProcess -and ($ownerProcess.CommandLine -like '*exhibition_runtime.py*') -and (([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - $state.updated) -lt 15)
    } catch { $alive = $false }
}
if (-not $alive) {
    $launchedAt = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 1000.0
    $runtimeArgs = @('-B','-u',('"' + (Join-Path $aiDir 'exhibition_runtime.py') + '"'),'run')
    if ($WebOnly) { $runtimeArgs += '--web-only' }
    $supervisor = Start-Process -FilePath $python -ArgumentList $runtimeArgs -WorkingDirectory $aiDir -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $runtimeDir 'supervisor.log') -RedirectStandardError (Join-Path $runtimeDir 'supervisor.err.log')
    $ready = $false
    for ($attempt = 0; $attempt -lt 90; $attempt++) {
        Start-Sleep -Seconds 1
        if (Test-Path -LiteralPath $statePath) {
            try {
                $state = Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json
                if ($state.updated -ge $launchedAt -and ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - $state.updated) -lt 5) { $ready = $true; break }
            } catch { }
        }
        if ($supervisor.HasExited) { break }
    }
    if (-not $ready) {
        Get-Content -LiteralPath (Join-Path $runtimeDir 'supervisor.log') -Tail 20
        throw 'Startup failed or timed out. Read supervisor.log and service logs.'
    }
} else { Write-Host 'Existing exhibition supervisor detected; services will not be duplicated.' }
if ($WebOnly) {
    $health = Invoke-RestMethod 'http://127.0.0.1:8000/health' -TimeoutSec 4
    if (-not $health.demoMode) { throw 'API is not in exhibition mode.' }
    foreach ($webPort in 8081,8082) {
        $response = Invoke-WebRequest "http://127.0.0.1:$webPort/" -UseBasicParsing -TimeoutSec 4
        Write-Host "Web $webPort HTTP $($response.StatusCode)"
    }
} else { & (Join-Path $aiDir 'Check-Exhibition.ps1') }
$adb = Join-Path $env:LOCALAPPDATA 'Android\sdk\platform-tools\adb.exe'
if (-not $WebOnly -and (Test-Path -LiteralPath $adb)) {
    $serial = & $adb -d get-serialno 2>$null
    if ($LASTEXITCODE -eq 0 -and $serial -and $serial.Trim() -ne 'unknown') {
        & $adb -s $serial.Trim() reverse tcp:8765 tcp:8765
        & $adb -s $serial.Trim() shell am start -W -n com.example.courtnow_camera/.MainActivity
        if ($LASTEXITCODE -ne 0) { Write-Warning 'Camera app could not start. Check the tablet and app installation.' }
    } else { Write-Warning 'Connect one USB tablet and approve USB debugging to start the camera app.' }
} elseif (-not $WebOnly) { Write-Warning 'Android platform-tools not found; open the camera app manually.' }
if (-not $NoBrowser) {
    Start-Process -FilePath $chrome -ArgumentList '--new-window','http://127.0.0.1:8081','http://127.0.0.1:8082'
}
