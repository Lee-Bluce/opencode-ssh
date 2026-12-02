<#
.SYNOPSIS
    Install the OpenCode SSH skill and CLI for Windows (user scope, no admin).

.DESCRIPTION
    Copies the CLI and skill into user-writable locations, builds the native
    askpass helper (askpass.exe) from the bundled C# source with the .NET
    Framework compiler, and writes a launcher. It never edits PATH, profiles,
    ssh_config, known_hosts, OpenCode permissions, or other skills, and it does
    not install Windows capabilities, Python, Git, or WSL.

    OpenSSH on Windows does not support ControlMaster multiplexing, so the
    Windows backend keeps one authenticated `ssh.exe` session alive and reuses
    it through an owner-only Named Pipe. See README.md for details.

.PARAMETER SourceDir
    Directory holding opencode-ssh, SKILL.md, askpass.cs. Defaults to this
    script's folder.

.PARAMETER Force
    Reinstall even if the same version is already present.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
#>
[CmdletBinding()]
param(
    [string]$SourceDir,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$ProductVersion = '1.0.0'

if (-not $SourceDir) { $SourceDir = $PSScriptRoot }
if (-not $SourceDir) { $SourceDir = (Get-Location).Path }

function Write-Step([string]$Message) { Write-Host "==> $Message" }
function Fail([string]$Message) {
    Write-Host "install.ps1: $Message" -ForegroundColor Red
    exit 1
}

# --- Preflight: verify everything before writing anything ---------------------

Write-Step 'Checking platform'
if ($env:OS -ne 'Windows_NT') {
    Fail 'this installer targets Windows only. Use install.sh on macOS/Linux.'
}
$os = [System.Environment]::OSVersion.Version
if ($os.Major -lt 10) {
    Fail "Windows 10 or newer is required (found $os)."
}
$arch = $env:PROCESSOR_ARCHITECTURE
Write-Host "    Windows $os ($arch), PowerShell $($PSVersionTable.PSVersion)"

Write-Step 'Locating Python 3.9+'
$python = $null
foreach ($name in @('python', 'python3', 'py')) {
    $cmd = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { continue }
    try {
        $ver = & $cmd.Source -c "import sys; print('%d.%d.%d' % sys.version_info[:3])" 2>$null
        $ok = & $cmd.Source -c "import sys; sys.exit(0 if sys.version_info >= (3,9) else 1)" 2>$null
        if ($LASTEXITCODE -eq 0) {
            $python = $cmd.Source
            Write-Host "    $python (Python $ver)"
            break
        }
    } catch { }
}
if (-not $python) {
    Fail 'Python 3.9+ not found on PATH. Install Python 3.9 or newer and re-run. This installer will not install it for you.'
}

Write-Step 'Locating system OpenSSH client tools'
$ssh = (Get-Command ssh.exe -ErrorAction SilentlyContinue | Select-Object -First 1)
$keygen = (Get-Command ssh-keygen.exe -ErrorAction SilentlyContinue | Select-Object -First 1)
$keyscan = (Get-Command ssh-keyscan.exe -ErrorAction SilentlyContinue | Select-Object -First 1)
if (-not $ssh) {
    Fail 'ssh.exe not found on PATH. Enable the "OpenSSH Client" optional feature (Settings > Apps > Optional features) and re-run.'
}
if (-not $keygen -or -not $keyscan) {
    Fail 'ssh-keygen.exe and ssh-keyscan.exe are required (they ship with the OpenSSH Client). Check your PATH.'
}
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'SilentlyContinue'
$sshVersion = (cmd /c "`"$($ssh.Source)`" -V 2>&1" 2>&1 | Out-String).Trim()
$ErrorActionPreference = $prevEap
Write-Host "    $($ssh.Source)"
Write-Host "    $sshVersion"

Write-Step 'Locating the .NET Framework C# compiler (for askpass.exe)'
$cscCandidates = @(
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
    (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
)
$csc = $cscCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $csc) {
    Fail 'csc.exe (.NET Framework 4) not found. It ships with Windows; if missing, install .NET Framework 4.x. The password helper cannot be built without it.'
}
Write-Host "    $csc"

Write-Step 'Verifying source files'
$srcCli = Join-Path $SourceDir 'opencode-ssh'
$srcSkill = Join-Path $SourceDir 'SKILL.md'
$srcAskpass = Join-Path $SourceDir 'askpass.cs'
foreach ($f in @($srcCli, $srcSkill, $srcAskpass)) {
    if (-not (Test-Path $f)) { Fail "missing source file: $f" }
}

# --- Destinations -------------------------------------------------------------

$installDir = Join-Path $env:LOCALAPPDATA 'Programs\opencode-ssh'
# OpenCode discovers global skills in ~/.config/opencode/skills (or
# $XDG_CONFIG_HOME/opencode/skills), not %APPDATA%. Match its resolution.
if ($env:XDG_CONFIG_HOME) {
    $configHome = $env:XDG_CONFIG_HOME
} elseif ($env:USERPROFILE) {
    $configHome = Join-Path $env:USERPROFILE '.config'
} else {
    $configHome = Join-Path $env:HOMEDRIVE $env:HOMEPATH
}
$skillDir = Join-Path $configHome 'opencode\skills\opencode-ssh'
$dataDir = Join-Path $env:LOCALAPPDATA 'opencode-ssh'
Write-Host "    CLI   -> $installDir"
Write-Host "    Skill -> $skillDir"

Write-Step 'Creating destination directories'
foreach ($dir in @($installDir, $skillDir, $dataDir)) {
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
}

function Install-Atomically([string]$Source, [string]$Destination) {
    $dir = Split-Path -Parent $Destination
    $tmp = Join-Path $dir ("." + (Split-Path -Leaf $Destination) + ".$PID.tmp")
    Copy-Item -LiteralPath $Source -Destination $tmp -Force
    Move-Item -LiteralPath $tmp -Destination $Destination -Force
}

# --- Build askpass.exe --------------------------------------------------------

Write-Step 'Building askpass.exe'
$askpassExe = Join-Path $installDir 'askpass.exe'
$askBuild = Join-Path $installDir ("askpass.$PID.tmp.exe")
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
& $csc /nologo /target:exe "/out:$askBuild" $srcAskpass | Out-Null
$cscExit = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($cscExit -ne 0 -or -not (Test-Path $askBuild)) {
    Fail 'failed to compile askpass.cs into askpass.exe.'
}
Move-Item -LiteralPath $askBuild -Destination $askpassExe -Force
Write-Host "    $askpassExe"

# --- Install CLI, skill, launcher --------------------------------------------

Write-Step 'Installing CLI and skill'
$cliTarget = Join-Path $installDir 'opencode-ssh.py'
Install-Atomically $srcCli $cliTarget

$skillTarget = Join-Path $skillDir 'SKILL.md'
Install-Atomically $srcSkill $skillTarget

$launcher = Join-Path $installDir 'opencode-ssh.cmd'
$launcherBody = @"
@echo off
rem Generated by install.ps1 - do not edit by hand.
"$python" "%~dp0opencode-ssh.py" %*
"@
$launcherTmp = Join-Path $installDir (".opencode-ssh.cmd.$PID.tmp")
Set-Content -LiteralPath $launcherTmp -Value $launcherBody -Encoding ASCII
Move-Item -LiteralPath $launcherTmp -Destination $launcher -Force
Write-Host "    $cliTarget"
Write-Host "    $launcher"
Write-Host "    $skillTarget"

Write-Step 'Verifying the installed CLI'
& $python $cliTarget --help | Out-Null
if ($LASTEXITCODE -ne 0) {
    Fail 'the installed CLI failed to run --help.'
}

Write-Host ''
Write-Host "Installed opencode-ssh $ProductVersion." -ForegroundColor Green
Write-Host 'The folder below is NOT added to PATH automatically. Call the launcher by full path,'
Write-Host 'or add it yourself if you understand the security implications:'
Write-Host "  $launcher" -ForegroundColor Cyan
Write-Host ''
Write-Host 'No SSH config, known_hosts, profile, OpenCode permissions, or other skills were changed.'
