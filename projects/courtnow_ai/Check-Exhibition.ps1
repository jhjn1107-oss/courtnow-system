$ErrorActionPreference = 'Stop'
$rootDir = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$runtimeDir = Join-Path $rootDir 'downloads\exhibition'
Write-Host "PostgreSQL: $((Get-Service postgresql-x64-18).Status)"
$health = Invoke-RestMethod 'http://127.0.0.1:8000/health' -TimeoutSec 4
if (-not $health.demoMode) { throw 'API is not in exhibition mode.' }
$gyms = Invoke-RestMethod 'http://127.0.0.1:8000/api/gyms' -TimeoutSec 4
foreach ($gym in $gyms) {
    Write-Host "Gym $($gym.id): stored courts=$($gym.data.courtCount), status entries=$($gym.data.courtStatus.Count), displayed courts=1"
    $observation = $gym.data.courtObservation.'0'
    Write-Host "AI observation: $($observation.status) / $($observation.reason) (unknown before tablet video is expected)"
}
foreach ($port in 8081,8082) {
    $response = Invoke-WebRequest "http://127.0.0.1:$port/" -UseBasicParsing -TimeoutSec 4
    Write-Host "Web $port HTTP $($response.StatusCode)"
}
$readyFile = Join-Path $runtimeDir 'ai-ready.json'
$ready = $null
for ($attempt=0; $attempt -lt 40; $attempt++) {
    if (Test-Path -LiteralPath $readyFile) {
        $candidate = Get-Content -Raw -LiteralPath $readyFile | ConvertFrom-Json
        if (Get-Process -Id $candidate.pid -ErrorAction SilentlyContinue) { $ready = $candidate; break }
    }
    Start-Sleep -Seconds 1
}
if (-not $ready) { throw 'AI model is not ready. Read downloads/exhibition/ai.log.' }
$cameraConnection = New-Object System.Net.Sockets.TcpClient
try {
    $connection = $cameraConnection.ConnectAsync('127.0.0.1', 8765)
    if (-not $connection.Wait(4000)) { throw 'Camera server port 8765 timed out.' }
    if (-not $cameraConnection.Connected) { throw 'Camera server port 8765 is unavailable.' }
} finally { $cameraConnection.Dispose() }
Write-Host "AI model loaded=$($ready.modelLoaded), device=$($ready.device), ROI=$($ready.roiMode), port=8765"
if ($ready.device -notlike 'cuda*') { Write-Warning 'CPU fallback in use. Review GPU logs before exhibition.' }
Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | ForEach-Object {
    Write-Host "Network $($_.InterfaceAlias): tablet camera address ws://$($_.IPv4Address.IPAddress):8765"
    Write-Host "Tablet connectivity check: http://$($_.IPv4Address.IPAddress):8000/health"
}
Write-Host "Display http://127.0.0.1:8081 | Kiosk http://127.0.0.1:8082"
Write-Host "Logs: $runtimeDir"
$networkRules = @(Get-NetFirewallRule -Name 'CourtNow-Exhibition-TCP-*' -ErrorAction SilentlyContinue)
if ($networkRules.Count -lt 2) {
    Write-Warning 'Dedicated LocalSubnet firewall rules are not installed. Existing Python Public-profile allow rules may apply. Run Setup-Exhibition-Network.ps1 once as administrator for both Private/Public hotspots.'
}
