<#
  Elevated helper started by 'step.ps1 wsl-engine' through a UAC prompt.
  Installs the WSL engine without a Linux distro (the distro is created later as "agenthub").
  ASCII-only on purpose.
#>
param([string]$LogPath)

$ErrorActionPreference = 'Continue'
$env:WSL_UTF8 = '1'
if ($LogPath) { Start-Transcript -Path $LogPath -Force | Out-Null }

$wsl = Join-Path $env:WINDIR 'System32\wsl.exe'
Write-Host 'Installing the WSL engine (no distro yet)...'
& $wsl --install --no-distribution
Write-Host "wsl --install exit code: $LASTEXITCODE"
& $wsl --update
Write-Host "wsl --update exit code: $LASTEXITCODE"
Write-Host 'If Windows asks for a restart, restart before continuing.'

if ($LogPath) { Stop-Transcript | Out-Null }
