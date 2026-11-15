$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot '.venv-win\Scripts\python.exe') -B -u (Join-Path $PSScriptRoot 'exhibition_runtime.py') stop
if ($LASTEXITCODE -ne 0) { throw 'Stop failed. Read downloads/exhibition/supervisor.log.' }
Write-Host 'PostgreSQL was not stopped. Existing reservations were not deleted.'
