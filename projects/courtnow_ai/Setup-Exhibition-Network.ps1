param([switch]$Remove)
$ErrorActionPreference = 'Stop'
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $extra = if ($Remove) { ' -Remove' } else { '' }
    Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -Wait -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"' + $extra)
    return
}
foreach ($port in 8000,8765) {
    $name = "CourtNow-Exhibition-TCP-$port"
    $existing = Get-NetFirewallRule -Name $name -ErrorAction SilentlyContinue
    if ($Remove) {
        if ($existing) { Remove-NetFirewallRule -Name $name }
    } elseif (-not $existing) {
        New-NetFirewallRule -Name $name -DisplayName $name -Direction Inbound -Action Allow -Protocol TCP -LocalPort $port -RemoteAddress LocalSubnet -Profile Private,Public | Out-Null
    }
}
Write-Host 'Only CourtNow TCP 8000/8765 rules were processed. Remote scope: LocalSubnet. PostgreSQL stays local.'
