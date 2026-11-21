<#
.SYNOPSIS
  One entry point for every setup step. Used by Claude Code (or by you) from the repo root:

    powershell -NoProfile -ExecutionPolicy Bypass -File scripts\windows\step.ps1 <step>

.DESCRIPTION
  Steps, in the order the runbook (CLAUDE.md) uses them:
    preflight          read-only checks of this PC
    wsl-engine         install/update WSL itself (UAC prompt; may need a reboot)
    create-distro      install Ubuntu 24.04 as a separate distro named "agenthub"
    open-terminal      open an Ubuntu (agenthub) terminal window for the human steps
    linux-user         print the Linux username (checks first-launch setup is done)
    sync               copy this repo into the distro (~/agent-hub/repo)
    root-base          packages, systemd, Node.js, linger            (runs as root, ~5-10 min)
    user-tools         Claude Code, Codex, Grok Build, agy, ductor   (~5-10 min)
    status             health report (never prints secrets)
    secrets            create ~/agent-hub/secrets.env and open it in Notepad
    detect-ids         find your Telegram user id + group id
    gen-config         write ductor config from secrets.env   (gen-config-dry = preview only)
    service            install/restart the ductor background service
    keepalive          keep WSL running after logon + no sleep on AC power
    tailscale-install  install Tailscale in the distro (for private links)
    tailscale-serve    publish ~/agent-hub/public over Tailscale HTTPS
    harden             cut the distro off from C:\ and Windows programs (recommended)
    unharden           undo harden
    agent-sudo         root mode: agents may use sudo without a password (inside the distro)
    agent-sudo-off     undo root mode
    restart-wsl        restart the distro
    logs               last 200 lines of the ductor log

  This file is ASCII-only on purpose: Windows PowerShell 5.1 misreads UTF-8 files without a BOM.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet('preflight', 'wsl-engine', 'create-distro', 'open-terminal', 'linux-user', 'sync',
        'root-base', 'user-tools', 'status', 'secrets', 'detect-ids', 'gen-config', 'gen-config-dry',
        'service', 'keepalive', 'tailscale-install', 'tailscale-serve', 'harden', 'unharden',
        'agent-sudo', 'agent-sudo-off', 'restart-wsl', 'logs')]
    [string]$Step,
    [string]$Distro = 'agenthub',
    [string]$BaseImage = 'Ubuntu-24.04'
)

# Native commands write progress to stderr; with 'Stop' Windows PowerShell 5.1 would turn that into
# terminating errors. We check $LASTEXITCODE explicitly instead.
$ErrorActionPreference = 'Continue'
$env:WSL_UTF8 = '1'   # make wsl.exe print UTF-8 instead of UTF-16
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$LocalDir = Join-Path $RepoRoot 'local'
if (-not (Test-Path -LiteralPath $LocalDir)) { New-Item -ItemType Directory -Path $LocalDir | Out-Null }
$Wsl = Join-Path $env:WINDIR 'System32\wsl.exe'
$TaskName = 'AgentHub-WSL-KeepAlive'

function Say([string]$Message) { Write-Host "==> $Message" }
function Good([string]$Message) { Write-Host " OK $Message" }
function Warn([string]$Message) { Write-Host "WARN $Message" }
function Human([string]$Message) { Write-Host ""; Write-Host "ACTION FOR YOU: $Message" }
function Next([string]$Message) { Write-Host ""; Write-Host "NEXT: $Message" }
function Fail([string]$Message) { Write-Host "ERROR $Message"; exit 1 }

function Test-WslReady {
    if (-not (Test-Path -LiteralPath $Wsl)) { return $false }
    & $Wsl --status *> $null
    return ($LASTEXITCODE -eq 0)
}

function Get-Distros {
    if (-not (Test-Path -LiteralPath $Wsl)) { return @() }
    $out = & $Wsl --list --quiet 2> $null
    if ($LASTEXITCODE -ne 0 -or $null -eq $out) { return @() }
    return @($out | ForEach-Object { ([string]$_ -replace "`0", '').Trim() } | Where-Object { $_ -ne '' })
}

function Test-Distro { return ((Get-Distros) -contains $Distro) }

function Get-LinuxUser {
    $u = & $Wsl -d $Distro --exec id -un 2> $null | Select-Object -First 1
    if ($null -eq $u) { return $null }
    return ([string]$u).Trim()
}

function Get-RequiredLinuxUser {
    if (-not (Test-Distro)) { Fail "Distro '$Distro' not found. Run: step.ps1 create-distro" }
    $u = Get-LinuxUser
    if (-not $u -or $u -eq 'root') {
        Fail "No normal Linux user yet. Run 'step.ps1 open-terminal', create your Linux username/password there, then retry."
    }
    return $u
}

function Get-UncHome([string]$User) {
    foreach ($prefix in @(('\\wsl.localhost\' + $Distro), ('\\wsl$\' + $Distro))) {
        $p = Join-Path $prefix ('home\' + $User)
        if (Test-Path -LiteralPath $p) { return $p }
    }
    Fail "Cannot reach the Linux home folder from Windows (\\wsl.localhost\$Distro\home\$User)."
}

# Runs a command inside the distro, streaming its output. Returns the exit code.
function Invoke-InWsl([string[]]$Command, [switch]$AsRoot) {
    $wslArgs = @('-d', $Distro)
    if ($AsRoot) { $wslArgs += @('-u', 'root') }
    $wslArgs += @('--cd', '~', '--exec') + $Command
    & $Wsl @wslArgs | Out-Host
    return $LASTEXITCODE
}

# Runs scripts/wsl/<Name> from the synced copy of the repo inside the distro.
function Invoke-HubScript([string]$User, [string]$Name, [string[]]$ScriptArgs = @(), [switch]$AsRoot) {
    $path = "/home/$User/agent-hub/repo/scripts/wsl/$Name"
    return (Invoke-InWsl -Command (@('/bin/bash', '-l', $path) + $ScriptArgs) -AsRoot:$AsRoot)
}

function Set-WslConfigValue([string]$Section, [string]$Key, [string]$Value) {
    $path = Join-Path $env:USERPROFILE '.wslconfig'
    $lines = @()
    if (Test-Path -LiteralPath $path) { $lines = @(Get-Content -LiteralPath $path) }
    $out = New-Object System.Collections.Generic.List[string]
    $inSection = $false; $done = $false; $seen = $false
    foreach ($line in $lines) {
        $trim = $line.Trim()
        if ($trim -match '^\[(.+)\]$') {
            if ($inSection -and -not $done) { $out.Add("$Key=$Value"); $done = $true }
            $inSection = ($Matches[1].Trim() -ieq $Section)
            if ($inSection) { $seen = $true }
            $out.Add($line)
            continue
        }
        if ($inSection -and ($trim -match ('^' + [regex]::Escape($Key) + '\s*='))) {
            if (-not $done) { $out.Add("$Key=$Value"); $done = $true }
            continue
        }
        $out.Add($line)
    }
    if ($inSection -and -not $done) { $out.Add("$Key=$Value"); $done = $true }
    if (-not $seen) {
        if ($out.Count -gt 0) { $out.Add('') }
        $out.Add("[$Section]")
        $out.Add("$Key=$Value")
    }
    if (Test-Path -LiteralPath $path) { Copy-Item -LiteralPath $path -Destination "$path.bak-agenthub" -Force }
    [System.IO.File]::WriteAllLines($path, $out, (New-Object System.Text.UTF8Encoding($false)))
}

function Restart-Distro {
    Say "Restarting distro $Distro"
    & $Wsl --terminate $Distro | Out-Host
    Start-Sleep -Seconds 3
    & $Wsl -d $Distro --cd '~' --exec /bin/true | Out-Host
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        Start-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    }
    Start-Sleep -Seconds 5
}

function Exit-With([int]$Code, [string]$NextHint) {
    if ($Code -ne 0) { Write-Host ""; Write-Host "Step '$Step' failed (exit $Code). Read the output above, fix, and re-run the same step."; exit $Code }
    if ($NextHint) { Next $NextHint }
    exit 0
}

switch ($Step) {

    'preflight' {
        $os = Get-CimInstance Win32_OperatingSystem
        Say "Windows: $($os.Caption) (build $($os.BuildNumber))"
        if ([int]$os.BuildNumber -lt 19045) { Warn 'Old Windows build. Windows 11 is recommended.' }
        $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator)
        Say "Running elevated: $isAdmin (not needed; steps that need admin ask through UAC)"
        $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
        Say "CPU virtualization enabled in firmware: $($cpu.VirtualizationFirmwareEnabled) (can read False when Hyper-V is already on; that is fine)"
        $drive = Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))
        Say ('Free space on {0}: {1:N1} GB (need ~20 GB)' -f $env:SystemDrive, ($drive.Free / 1GB))
        if (Test-WslReady) { Say 'WSL: installed'; & $Wsl --version | Out-Host } else { Warn 'WSL: not installed or not ready' }
        $d = Get-Distros
        $list = if ($d.Count -gt 0) { $d -join ', ' } else { '(none)' }
        Say "WSL distros: $list"
        if ($d -contains $Distro) { Good "Target distro '$Distro' exists" }
        foreach ($tool in @('git', 'wt', 'winget')) {
            $c = Get-Command $tool -ErrorAction SilentlyContinue
            if ($c) { Good "$tool found" } else { Warn "$tool not found" }
        }
        $hint = if (-not (Test-WslReady)) { 'step.ps1 wsl-engine' } elseif (-not ($d -contains $Distro)) { 'step.ps1 create-distro' } else { 'step.ps1 linux-user' }
        Exit-With 0 $hint
    }

    'wsl-engine' {
        if (Test-WslReady) {
            Say 'WSL is installed. Updating it (a UAC prompt may appear)...'
            & $Wsl --update | Out-Host
            & $Wsl --version | Out-Host
            Exit-With 0 'step.ps1 create-distro'
        }
        $log = Join-Path $LocalDir 'wsl-engine.log'
        Human 'A Windows admin prompt (UAC) will appear. Click Yes.'
        try {
            Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -ArgumentList @(
                '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $PSScriptRoot 'wsl-engine.ps1') + '"'),
                '-LogPath', ('"' + $log + '"')) | Out-Null
        } catch { Fail "The admin prompt was cancelled or failed: $($_.Exception.Message)" }
        if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log | Out-Host }
        if (Test-WslReady) { Exit-With 0 'step.ps1 create-distro' }
        Human 'Restart Windows to finish installing WSL. After the restart, open Claude Code in this folder again and say: continue.'
        exit 2
    }

    'create-distro' {
        if (-not (Test-WslReady)) { Fail 'WSL is not ready. Run: step.ps1 wsl-engine' }
        Set-WslConfigValue -Section 'general' -Key 'instanceIdleTimeout' -Value '-1'
        Set-WslConfigValue -Section 'wsl2' -Key 'vmIdleTimeout' -Value '-1'
        Good 'Disabled WSL idle shutdown in %USERPROFILE%\.wslconfig (applies after the next WSL restart)'
        if (Test-Distro) {
            Good "Distro '$Distro' already exists."
        } else {
            Say "Installing $BaseImage as a separate distro named '$Distro' (downloads ~1 GB)..."
            & $Wsl --install $BaseImage --name $Distro --no-launch | Out-Host
            $installCode = $LASTEXITCODE
            if (-not (Test-Distro)) {
                Fail "Install failed (exit $installCode). Run 'step.ps1 wsl-engine' to update WSL (the --name option needs a recent WSL), then re-run."
            }
            Good "Distro '$Distro' installed."
        }
        Human "Run 'step.ps1 open-terminal'. In the new window, pick a Linux username (lowercase, e.g. peiqing) and a password you will remember (needed for sudo). Then type 'exit' and say you are done."
        Exit-With 0 'step.ps1 open-terminal   (then, after the human finished: step.ps1 linux-user)'
    }

    'open-terminal' {
        if (-not (Test-Distro)) { Fail "Distro '$Distro' not found. Run: step.ps1 create-distro" }
        # Opens in the default terminal app (Windows Terminal on Windows 11).
        Start-Process -FilePath $Wsl -ArgumentList @('-d', $Distro, '--cd', '~')
        Good "Opened an Ubuntu ($Distro) terminal window. If you don't see it, check the taskbar."
        exit 0
    }

    'linux-user' {
        $u = Get-RequiredLinuxUser
        Good "Linux user: $u"
        Exit-With 0 'step.ps1 sync'
    }

    'sync' {
        $u = Get-RequiredLinuxUser
        $hubUnc = Join-Path (Get-UncHome $u) 'agent-hub'
        $dest = Join-Path $hubUnc 'repo'
        if (-not (Test-Path -LiteralPath $hubUnc)) { New-Item -ItemType Directory -Path $hubUnc | Out-Null }
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
        New-Item -ItemType Directory -Path $dest | Out-Null
        foreach ($item in @('CLAUDE.md', 'README.md', 'docs', 'scripts', 'templates')) {
            $src = Join-Path $RepoRoot $item
            if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $dest -Recurse -Force }
        }
        Exit-With (Invoke-HubScript -User $u -Name '00-fixup.sh') 'step.ps1 root-base'
    }

    'root-base' {
        $u = Get-RequiredLinuxUser
        $code = Invoke-HubScript -User $u -Name '10-root-base.sh' -ScriptArgs @($u) -AsRoot
        if ($code -eq 3) { Restart-Distro; Say 'systemd should be on now; running root-base again'; $code = Invoke-HubScript -User $u -Name '10-root-base.sh' -ScriptArgs @($u) -AsRoot }
        Exit-With $code 'step.ps1 user-tools'
    }

    'user-tools' {
        $u = Get-RequiredLinuxUser
        Exit-With (Invoke-HubScript -User $u -Name '20-user-tools.sh') 'logins (docs/logins.md), then step.ps1 status'
    }

    'status' {
        $u = Get-RequiredLinuxUser
        $code = Invoke-HubScript -User $u -Name '30-status.sh'
        $task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        if ($task) { Say "Windows keep-alive task: $($task.State)" } else { Say 'Windows keep-alive task: not installed' }
        exit $code
    }

    'secrets' {
        $u = Get-RequiredLinuxUser
        $code = Invoke-HubScript -User $u -Name '35-secrets-init.sh'
        if ($code -ne 0) { exit $code }
        $file = Join-Path (Get-UncHome $u) 'agent-hub\secrets.env'
        Start-Process -FilePath 'notepad.exe' -ArgumentList ('"' + $file + '"')
        Human 'Notepad opened secrets.env. Paste each bot token next to MAIN_TOKEN= / SUB1_TOKEN= ..., save (Ctrl+S), close Notepad, then say you are done. Do NOT paste tokens into the chat.'
        Exit-With 0 'step.ps1 detect-ids'
    }

    'detect-ids' {
        $u = Get-RequiredLinuxUser
        Exit-With (Invoke-HubScript -User $u -Name '70-detect-ids.sh') 'step.ps1 gen-config'
    }

    'gen-config' {
        $u = Get-RequiredLinuxUser
        Exit-With (Invoke-HubScript -User $u -Name '80-gen-config.sh') 'step.ps1 service'
    }

    'gen-config-dry' {
        $u = Get-RequiredLinuxUser
        Exit-With (Invoke-HubScript -User $u -Name '80-gen-config.sh' -ScriptArgs @('--dry-run')) 'step.ps1 gen-config'
    }

    'service' {
        $u = Get-RequiredLinuxUser
        Exit-With (Invoke-HubScript -User $u -Name '40-service.sh') 'step.ps1 keepalive (once), then test from Telegram'
    }

    'logs' {
        $u = Get-RequiredLinuxUser
        exit (Invoke-HubScript -User $u -Name '90-logs.sh')
    }

    'keepalive' {
        $null = Get-RequiredLinuxUser
        Set-WslConfigValue -Section 'general' -Key 'instanceIdleTimeout' -Value '-1'
        Set-WslConfigValue -Section 'wsl2' -Key 'vmIdleTimeout' -Value '-1'
        Good '.wslconfig: idle shutdown disabled'

        & powercfg.exe /change standby-timeout-ac 0 | Out-Host
        & powercfg.exe /change hibernate-timeout-ac 0 | Out-Host
        Good 'Power: never sleep / hibernate while plugged in (the screen can still turn off)'

        $appDir = Join-Path $env:LOCALAPPDATA 'AgentHub'
        if (-not (Test-Path -LiteralPath $appDir)) { New-Item -ItemType Directory -Path $appDir | Out-Null }
        $loop = Join-Path $appDir 'keepalive-loop.ps1'
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'keepalive-loop.ps1') -Destination $loop -Force

        $ps = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $conhost = Join-Path $env:WINDIR 'System32\conhost.exe'
        $argLine = '--headless "' + $ps + '" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $loop + '" -Distro ' + $Distro
        $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
        $action = New-ScheduledTaskAction -Execute $conhost -Argument $argLine
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $me
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
            -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)
        $principal = New-ScheduledTaskPrincipal -UserId $me -LogonType Interactive -RunLevel Limited
        try {
            Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal `
                -Description 'Keeps the agenthub WSL distro (Telegram AI agents) running after you log in.' -Force -ErrorAction Stop | Out-Null
        } catch {
            Fail "Could not create the scheduled task: $($_.Exception.Message). Re-run this step from PowerShell opened with 'Run as administrator'."
        }
        Start-ScheduledTask -TaskName $TaskName
        Start-Sleep -Seconds 5
        Good "Scheduled task '$TaskName' installed and started (log: $appDir\keepalive.log)"
        Human 'After a Windows restart you must log in once (locking the screen afterwards is fine). Optional: Sysinternals Autologon removes even that step (see docs/troubleshooting.md).'
        Exit-With 0 'test from Telegram (docs/daily-usage.md), then optionally step.ps1 tailscale-install'
    }

    'tailscale-install' {
        $u = Get-RequiredLinuxUser
        $code = Invoke-HubScript -User $u -Name '50-tailscale.sh' -ScriptArgs @('install') -AsRoot
        if ($code -eq 0) {
            Human "In the Ubuntu window (step.ps1 open-terminal) run:  sudo tailscale up --hostname=agenthub   then open the printed link and approve. Also install the Tailscale app on your phone and log in with the same account."
        }
        Exit-With $code 'step.ps1 tailscale-serve (after the human logged in)'
    }

    'tailscale-serve' {
        $u = Get-RequiredLinuxUser
        Exit-With (Invoke-HubScript -User $u -Name '50-tailscale.sh' -ScriptArgs @('serve', $u) -AsRoot) 'step.ps1 gen-config, then step.ps1 service'
    }

    'harden' {
        $u = Get-RequiredLinuxUser
        $code = Invoke-HubScript -User $u -Name '60-harden.sh' -ScriptArgs @($u) -AsRoot
        if ($code -ne 0) { exit $code }
        Restart-Distro
        Exit-With (Invoke-HubScript -User $u -Name '30-status.sh') 'step.ps1 gen-config, then step.ps1 service (refreshes the agents'' environment note)'
    }

    'unharden' {
        $u = Get-RequiredLinuxUser
        $code = Invoke-HubScript -User $u -Name '60-harden.sh' -ScriptArgs @($u, '--undo') -AsRoot
        if ($code -ne 0) { exit $code }
        Restart-Distro
        Exit-With 0 'Windows drives are mounted again under /mnt/c. Run step.ps1 harden when done.'
    }

    'agent-sudo' {
        $u = Get-RequiredLinuxUser
        Exit-With (Invoke-HubScript -User $u -Name '65-agent-sudo.sh' -ScriptArgs @($u) -AsRoot) 'step.ps1 gen-config, then step.ps1 service (tells the agents they have root)'
    }

    'agent-sudo-off' {
        $u = Get-RequiredLinuxUser
        Exit-With (Invoke-HubScript -User $u -Name '65-agent-sudo.sh' -ScriptArgs @($u, '--undo') -AsRoot) 'step.ps1 gen-config, then step.ps1 service'
    }

    'restart-wsl' {
        Restart-Distro
        Exit-With 0 'step.ps1 status'
    }
}
