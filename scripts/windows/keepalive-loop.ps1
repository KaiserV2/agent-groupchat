<#
  Started at logon by the scheduled task "AgentHub-WSL-KeepAlive" (installed by 'step.ps1 keepalive').
  Holds one wsl.exe session open so the agenthub distro (and the ductor bots inside it) keep running,
  and restarts it if WSL is shut down or updated. Log: %LOCALAPPDATA%\AgentHub\keepalive.log
  ASCII-only on purpose.
#>
param([string]$Distro = 'agenthub')

$ErrorActionPreference = 'Continue'
$env:WSL_UTF8 = '1'
$dir = Join-Path $env:LOCALAPPDATA 'AgentHub'
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
$log = Join-Path $dir 'keepalive.log'
$wsl = Join-Path $env:WINDIR 'System32\wsl.exe'
$delay = 10

while ($true) {
    if ((Test-Path -LiteralPath $log) -and ((Get-Item -LiteralPath $log).Length -gt 1MB)) {
        Move-Item -LiteralPath $log -Destination "$log.old" -Force
    }
    $started = Get-Date
    Add-Content -LiteralPath $log -Value ('{0}  starting keep-alive session for {1}' -f $started.ToString('s'), $Distro)
    & $wsl -d $Distro --exec /usr/bin/sleep infinity
    $code = $LASTEXITCODE
    $ran = (New-TimeSpan -Start $started -End (Get-Date)).TotalSeconds
    if ($ran -gt 300) { $delay = 10 } else { $delay = [Math]::Min($delay * 2, 300) }
    Add-Content -LiteralPath $log -Value ('{0}  wsl exited (code {1}) after {2:N0}s; retrying in {3}s' -f (Get-Date).ToString('s'), $code, $ran, $delay)
    Start-Sleep -Seconds $delay
}
