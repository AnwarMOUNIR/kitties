# Kitten Tower - full release packaging for Windows + Linux Desktop + Linux server + Steam depot.
#
# Usage (from anywhere):
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\package_release.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\package_release.ps1 -OutputRoot dist\coop\stage -LogDir redo-state\coop\stage
#
# Pipeline:
#   1. tools/export_release.ps1 -> <OutputRoot>\windows, \steam, \linux, \linux-server
#   2. BUILD_INFO.json (+ copies of RELEASE_NOTES.md / THIRD_PARTY_NOTICES.txt when present)
#   3. portable ZIP (KittenTower-<ver>-windows.zip)
#   3b. Linux Desktop README + Unix-mode ZIP (KittenTower-<ver>-linux-x86_64.zip)
#   4. Linux server README + Unix-mode ZIP (KittenTower-<ver>-linux-server.zip)
#   5. NSIS installer (KittenTower-<ver>-Setup.exe) via tools/installer.nsi and
#      the NSIS 3.13 cached under _legacy/pre-redo-*/tools/cache/nsis (or -NsisDir)
#   6. Steam depot folder: config-gated; without STEAM_APP_ID (-SteamAppId or env)
#      and STEAM_DEPOT_ID no appid/vdf are produced and an owner blocker note
#      (STEAM_BLOCKER.md + redo-state/coop/steam_status.json) is written instead
#   7. SHA256SUMS.txt manifest
#   8. tools/audit_release.py (manifest, PCK exclusion/reference-leak, ZIPs, Steam gate)
#
# Nothing here fakes a pass: export/compile/audit failures stop the pipeline
# with a non-zero exit code. Early/staged runs can pass -SkipExport/-SkipServer/
# -SkipInstaller/-SkipAudit when validating individual stages.

[CmdletBinding()]
param(
    [string]$OutputRoot = 'dist',
    [string]$LogDir = 'redo-state/coop',
    [string]$Version = '',
    [switch]$SkipExport,
    [switch]$SkipInstaller,
    [switch]$SkipLinuxClient,
    [switch]$SkipServer,
    [switch]$SkipAudit,
    [switch]$NoOwnerCatRequirement,
    [switch]$IncludeMacOS,
    [string]$NsisDir = '',
    [string]$SteamAppId = '',
    [string]$SteamDepotId = '',
    [string]$Godot = ''
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot

function Resolve-FullPath([string]$Path) {
    if ([IO.Path]::IsPathRooted($Path)) { return [IO.Path]::GetFullPath($Path) }
    return [IO.Path]::GetFullPath((Join-Path $root $Path))
}

function Write-Utf8NoBom([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-RelativePath([string]$Base, [string]$Path) {
    $baseFull = [IO.Path]::GetFullPath($Base).TrimEnd('\') + '\'
    $pathFull = [IO.Path]::GetFullPath($Path)
    if (-not $pathFull.StartsWith($baseFull, [StringComparison]::OrdinalIgnoreCase)) { throw "Path outside base: $Path" }
    return $pathFull.Substring($baseFull.Length).Replace('\', '/')
}

$outputRootFull = Resolve-FullPath $OutputRoot
$logDirFull = Resolve-FullPath $LogDir
New-Item -ItemType Directory -Force -Path $outputRootFull, $logDirFull | Out-Null

# --- version -----------------------------------------------------------------
if (-not $Version) {
    $projectFile = Join-Path $root 'project.godot'
    if (Test-Path -LiteralPath $projectFile) {
        $pt = [IO.File]::ReadAllText($projectFile)
        if ($pt -match 'config/version="([^"]+)"') { $Version = $Matches[1] }
    }
}
if (-not $Version) { $Version = '0.1.2' }
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Version must be x.y.z, got '$Version'." }

function Invoke-PyScript([string[]]$PyArgs) {
    if (Get-Command py -ErrorAction SilentlyContinue) {
        & py -3 @PyArgs
    } else {
        & python @PyArgs
    }
}

function New-UnixModeZip([string]$SourceDir, [string]$DestZip) {
    if (Test-Path -LiteralPath $DestZip) { Remove-Item -LiteralPath $DestZip -Force }
    $pyCode = @'
import os, shutil, sys, time, zipfile
from pathlib import Path
src_dir, dst_zip = Path(sys.argv[1]), Path(sys.argv[2])
mtime = time.localtime()[:6]
with zipfile.ZipFile(dst_zip, 'w', zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True) as z:
    for f in sorted(p for p in src_dir.rglob('*') if p.is_file()):
        rel = f.relative_to(src_dir).as_posix()
        is_exec = rel.endswith('.x86_64') or rel.endswith('.sh')
        mode = 0o100755 if is_exec else 0o100644
        zi = zipfile.ZipInfo(rel, mtime)
        zi.create_system = 3
        zi.external_attr = (mode << 16)
        zi.compress_type = zipfile.ZIP_DEFLATED
        zi.file_size = f.stat().st_size
        with f.open('rb') as r, z.open(zi, 'w') as w:
            shutil.copyfileobj(r, w)
'@
    if (Get-Command py -ErrorAction SilentlyContinue) {
        $pyCode | & py -3 - $SourceDir $DestZip
    } else {
        $pyCode | & python - $SourceDir $DestZip
    }
    if ($LASTEXITCODE -ne 0) { throw "Unix-mode ZIP creation failed for $DestZip (exit $LASTEXITCODE)." }
}

$winDir = Join-Path $outputRootFull 'windows'
$steamDir = Join-Path $outputRootFull 'steam'
$linuxDir = Join-Path $outputRootFull 'linux'
$serverDir = Join-Path $outputRootFull 'linux-server'
$buildInfoPath = Join-Path $outputRootFull 'BUILD_INFO.json'
$portableZip = Join-Path $outputRootFull ("KittenTower-{0}-windows.zip" -f $Version)
$linuxZip = Join-Path $outputRootFull ("KittenTower-{0}-linux-x86_64.zip" -f $Version)
$serverZip = Join-Path $outputRootFull ("KittenTower-{0}-linux-server.zip" -f $Version)
$setupExe = Join-Path $outputRootFull ("KittenTower-{0}-Setup.exe" -f $Version)
$blockerPath = Join-Path $outputRootFull 'STEAM_BLOCKER.md'
$manifestPath = Join-Path $outputRootFull 'SHA256SUMS.txt'
$startedUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$steps = @()
function Add-Step([string]$Name, [string]$Status) {
    $script:steps += [ordered]@{ step = $Name; status = $Status; at_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ') }
    Write-Output ("PACKAGE {0} {1}" -f $Status, $Name)
}

Write-Output ("PACKAGE start version={0} output={1} log={2}" -f $Version, $outputRootFull, $logDirFull)

# --- 1. exports --------------------------------------------------------------
$presetsBuilt = @()
if (-not $SkipExport) {
    $exportScript = Join-Path $PSScriptRoot 'export_release.ps1'
    $exportArgs = @{
        OutputRoot = $OutputRoot
        LogDir = $LogDir
    }
    if ($SkipLinuxClient) { $exportArgs['SkipLinuxClient'] = $true }
    if ($SkipServer) { $exportArgs['SkipServer'] = $true }
    if ($Godot) { $exportArgs['Godot'] = $Godot }
    & $exportScript @exportArgs
    if ($LASTEXITCODE -ne 0) { throw "export_release.ps1 failed (exit $LASTEXITCODE)." }
    $presetsBuilt = @('Windows Portable', 'Steam Windows')
    if (-not $SkipLinuxClient) { $presetsBuilt += 'Linux Desktop' }
    if (-not $SkipServer) { $presetsBuilt += 'Linux Server' }
    Add-Step 'export' 'PASS'
} else {
    Add-Step 'export' 'SKIPPED'
    if (Test-Path -LiteralPath $winDir) { $presetsBuilt += 'Windows Portable' }
    if (Test-Path -LiteralPath $steamDir) { $presetsBuilt += 'Steam Windows' }
    if (-not $SkipLinuxClient -and (Test-Path -LiteralPath $linuxDir)) { $presetsBuilt += 'Linux Desktop' }
    if (-not $SkipServer -and (Test-Path -LiteralPath $serverDir)) { $presetsBuilt += 'Linux Server' }
}

foreach ($required in @((Join-Path $winDir 'KittenTower.exe'), (Join-Path $winDir 'KittenTower.pck'), (Join-Path $steamDir 'KittenTower.exe'), (Join-Path $steamDir 'KittenTower.pck'))) {
    if (-not (Test-Path -LiteralPath $required)) { throw "Required exported artifact missing: $required" }
}
if (-not $SkipLinuxClient) {
    foreach ($required in @((Join-Path $linuxDir 'KittenTower.x86_64'), (Join-Path $linuxDir 'KittenTower.pck'))) {
        if (-not (Test-Path -LiteralPath $required)) { throw "Required Linux client artifact missing: $required" }
    }
}
if (-not $SkipServer) {
    foreach ($required in @((Join-Path $serverDir 'KittenTowerServer.x86_64'), (Join-Path $serverDir 'KittenTowerServer.pck'))) {
        if (-not (Test-Path -LiteralPath $required)) { throw "Required server artifact missing: $required" }
    }
}

# --- 2. stage docs + BUILD_INFO ---------------------------------------------
$notesCopied = $false
$noticesCopied = $false
$docSubs = @('windows', 'steam')
if (-not $SkipLinuxClient) { $docSubs += 'linux' }
foreach ($sub in $docSubs) {
    $dir = Join-Path $outputRootFull $sub
    $srcNotes = Join-Path $root 'RELEASE_NOTES.md'
    if (Test-Path -LiteralPath $srcNotes) {
        Copy-Item -LiteralPath $srcNotes -Destination (Join-Path $dir 'RELEASE_NOTES.md') -Force
        $notesCopied = $true
    }
    $srcNotices = Join-Path $root 'THIRD_PARTY_NOTICES.txt'
    if (Test-Path -LiteralPath $srcNotices) {
        Copy-Item -LiteralPath $srcNotices -Destination (Join-Path $dir 'THIRD_PARTY_NOTICES.txt') -Force
        $noticesCopied = $true
    }
}

$godotVersion = ''
$console = Join-Path $root 'tools\engine\Godot_v4.7.2-stable_win64_console.exe'
if (-not (Test-Path -LiteralPath $console)) { $console = Join-Path $root 'Godot_v4.7.2-stable_win64_console.exe' }
if ($Godot) { $console = $Godot } elseif ($env:GODOT_BIN) { $console = $env:GODOT_BIN }
if (Test-Path -LiteralPath $console) {
    try {
        $prevEapV = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $verOut = & $console --version 2>&1 | Select-Object -First 1
        $ErrorActionPreference = $prevEapV
        $godotVersion = ([string]$verOut).Trim()
    } catch { $godotVersion = '' }
}
if (-not $godotVersion) { $godotVersion = '4.7.2.stable' }

$payloads = @()
$payloadSpecs = @(
    @{ Rel = 'windows/KittenTower.exe'; Required = $true },
    @{ Rel = 'windows/KittenTower.pck'; Required = $true },
    @{ Rel = 'steam/KittenTower.exe'; Required = $true },
    @{ Rel = 'steam/KittenTower.pck'; Required = $true }
)
if (-not $SkipLinuxClient) {
    $payloadSpecs += @{ Rel = 'linux/KittenTower.x86_64'; Required = $true }
    $payloadSpecs += @{ Rel = 'linux/KittenTower.pck'; Required = $true }
}
if (-not $SkipServer) {
    $payloadSpecs += @{ Rel = 'linux-server/KittenTowerServer.x86_64'; Required = $true }
    $payloadSpecs += @{ Rel = 'linux-server/KittenTowerServer.pck'; Required = $true }
}
foreach ($spec in $payloadSpecs) {
    $full = Join-Path $outputRootFull ($spec.Rel -replace '/', '\')
    if (Test-Path -LiteralPath $full) {
        $payloads += [ordered]@{
            path = $spec.Rel
            bytes = (Get-Item -LiteralPath $full).Length
            sha256 = Get-Sha256 $full
        }
    }
}
$buildInfo = [ordered]@{
    name = 'Kitten Tower'
    version = $Version
    built_at_utc = $startedUtc
    godot_version = $godotVersion
    host = [ordered]@{
        computer = $env:COMPUTERNAME
        os = [System.Environment]::OSVersion.VersionString
        ps = $PSVersionTable.PSVersion.ToString()
    }
    presets = $presetsBuilt
    payloads = $payloads
    release_notes_bundled = $notesCopied
    third_party_notices_bundled = $noticesCopied
    steam = [ordered]@{ configured = $false; depot_dir = 'steam' }
    owner_override = [ordered]@{
        enabled = $true
        cat_body = 'assets/cats/kitten_body.glb'
        skins = 'assets/skins/'
        note = 'Owner-directed (2026-12-16): the preserved pre-redo Meshy cat body is reused as the shared 3D cat body, varied per cat by 2D skin textures. This is the only legacy runtime import; every other legacy runtime asset stays excluded. Enforced by the release archive and PCK audits.'
    }
    notes = 'Release build produced by tools/package_release.ps1. Offline game is complete; Steam identity/upload is owner-blocked (see STEAM_BLOCKER.md).'
}
Write-Utf8NoBom $buildInfoPath (($buildInfo | ConvertTo-Json -Depth 8) + "`n")
foreach ($sub in @('windows', 'steam')) {
    Copy-Item -LiteralPath $buildInfoPath -Destination (Join-Path (Join-Path $outputRootFull $sub) 'BUILD_INFO.json') -Force
}
if (-not $SkipLinuxClient) {
    Copy-Item -LiteralPath $buildInfoPath -Destination (Join-Path $linuxDir 'BUILD_INFO.json') -Force
}
if (-not $SkipServer) {
    Copy-Item -LiteralPath $buildInfoPath -Destination (Join-Path $serverDir 'BUILD_INFO.json') -Force
}
Add-Step 'build_info' 'PASS'

# --- 3. portable ZIP ---------------------------------------------------------
if (Test-Path -LiteralPath $portableZip) { Remove-Item -LiteralPath $portableZip -Force }
Compress-Archive -Path (Join-Path $winDir '*') -DestinationPath $portableZip -CompressionLevel Optimal
if (-not (Test-Path -LiteralPath $portableZip) -or (Get-Item -LiteralPath $portableZip).Length -le 0) { throw "Portable ZIP not created: $portableZip" }
Add-Step 'portable_zip' 'PASS'

# --- 3b. Linux Desktop player README + Unix-mode ZIP -------------------------
if (-not $SkipLinuxClient) {
    $linuxReadme = @'
Kitten Tower - Linux Desktop player build (x86_64)
==================================================
This package contains the self-contained Godot 4.7.2 Linux x86_64 player build:
  KittenTower.x86_64         native Linux x86_64 binary (Vulkan Forward+, executable 0755)
  KittenTower.pck            game pack loaded alongside the binary
  RELEASE_NOTES.md           release notes & controls
  THIRD_PARTY_NOTICES.txt    third-party engine/font notices
  BUILD_INFO.json            build/version metadata

Run (from this directory):
  chmod +x KittenTower.x86_64   # already 0755 in the ZIP, safe if your unzip tool stripped it
  ./KittenTower.x86_64

Requirements:
  - 64-bit Linux (x86_64, glibc) with a Vulkan-capable GPU/driver (Mesa RADV/ANV or NVIDIA)
  - X11 or Wayland desktop session and PipeWire / PulseAudio / ALSA audio

Saves & photos:
  ~/.local/share/godot/app_userdata/Kitten Tower/
'@
    Write-Utf8NoBom (Join-Path $linuxDir 'LINUX_README.txt') ($linuxReadme.Replace("`r`n", "`n") + "`n")
    New-UnixModeZip $linuxDir $linuxZip
    if (-not (Test-Path -LiteralPath $linuxZip) -or (Get-Item -LiteralPath $linuxZip).Length -le 0) { throw "Linux Desktop ZIP not created: $linuxZip" }
    Add-Step 'linux_desktop_zip' 'PASS'
}

# --- 4. Linux server README + ZIP -------------------------------------------
if (-not $SkipServer) {
    $serverReadme = @'
Kitten Tower - authoritative co-op room server (Linux x64, headless)
===================================================================
This package contains the exported Godot 4.7.2 Linux headless server build:
  KittenTowerServer.x86_64   native Linux x64 binary (no rendering)
  KittenTowerServer.pck      game/server pack loaded by the binary
  BUILD_INFO.json            build/version metadata

Run (from this directory):
  chmod +x KittenTowerServer.x86_64
  ./KittenTowerServer.x86_64 --headless -- --port 28700 --bind 0.0.0.0

Local staging default binds 127.0.0.1 only. Pass --bind 0.0.0.0 only when the
owner has approved a public deployment/firewall; never expose a staging port
to the internet by accident.

Options after `--`:
  --port <n>                hub listen port (default 28700)
  --bind <ip>               bind address (default 127.0.0.1)
  --room-code <6 HEX>       loopback shard mode: host one forced-code room on
                            the code-derived loopback port (28700 + code%1000)
  --max-rooms <n>           hub room cap (default 32)
  --claim-ttl-ms <n>        default prop/piano claim lifetime (default 5000)
  --max-claim-ttl-ms <n>    hard claim lifetime cap (default 10000)
  --reconnect-grace-ms <n>  seat reconnect grace (default 30000; 0 disables)
  --ready-file <path>       write a JSON readiness file once listening
  --log-requests            log request kind/peer lines
  --quiet                   suppress routine lines

Health check: the process prints COOP_SERVER_READY port=<p> bind=<ip> mode=<hub|shard>.
Room codes are six uppercase hex characters; no secrets, test issuers or
external services are involved. Full protocol: docs/OPERATIONS.md and
server/COOP_PROTOCOL.md in the source repository.

The client connects from the game's Rooms screen (game/coop/coop_client.gd).
Offline play is complete without this server. Real public deployment, domain
and credentials are owner-only decisions.
'@
    Write-Utf8NoBom (Join-Path $serverDir 'SERVER_README.txt') ($serverReadme.Replace("`r`n", "`n") + "`n")
    New-UnixModeZip $serverDir $serverZip
    if (-not (Test-Path -LiteralPath $serverZip) -or (Get-Item -LiteralPath $serverZip).Length -le 0) { throw "Linux server ZIP not created: $serverZip" }
    Add-Step 'linux_server_zip' 'PASS'
}

# --- 5. NSIS installer -------------------------------------------------------
if (-not $SkipInstaller) {
    $makensis = ''
    if ($NsisDir) {
        $candidate = Join-Path $NsisDir 'makensis.exe'
        if (Test-Path -LiteralPath $candidate) { $makensis = [IO.Path]::GetFullPath($candidate) }
    }
    if (-not $makensis -and $env:NSIS_DIR) {
        $candidate = Join-Path $env:NSIS_DIR 'makensis.exe'
        if (Test-Path -LiteralPath $candidate) { $makensis = [IO.Path]::GetFullPath($candidate) }
    }
    if (-not $makensis) {
        $legacyRoot = Join-Path $root '_legacy'
        if (Test-Path -LiteralPath $legacyRoot) {
            $found = Get-ChildItem -LiteralPath $legacyRoot -Directory -ErrorAction SilentlyContinue |
                Sort-Object Name -Descending |
                ForEach-Object { Join-Path $_.FullName 'tools\cache\nsis\nsis-3.13\makensis.exe' } |
                Where-Object { Test-Path -LiteralPath $_ } |
                Select-Object -First 1
            if ($found) { $makensis = [IO.Path]::GetFullPath($found) }
        }
    }
    if (-not $makensis) { throw 'makensis.exe not found. Pass -NsisDir <NSIS dir> or set NSIS_DIR (expected under _legacy/pre-redo-*/tools/cache/nsis/nsis-3.13).' }

    if (Test-Path -LiteralPath $setupExe) { Remove-Item -LiteralPath $setupExe -Force }
    $nsi = Join-Path $PSScriptRoot 'installer.nsi'
    $nsisArgs = @("/V2", "/DVERSION=$Version", "/DSRC_DIR=$winDir", "/DOUT_FILE=$setupExe")
    if ((Test-Path -LiteralPath (Join-Path $winDir 'RELEASE_NOTES.md')) -and (Test-Path -LiteralPath (Join-Path $winDir 'THIRD_PARTY_NOTICES.txt'))) {
        $nsisArgs += '/DINCLUDE_NOTICES'
    }
    $icon = Join-Path $PSScriptRoot 'installer-icon.ico'
    if (Test-Path -LiteralPath $icon) { $nsisArgs += "/DICON_FILE=$icon" }
    $nsisArgs += $nsi
    $compileLog = Join-Path $logDirFull 'installer-compile.log'
    $swNsis = [System.Diagnostics.Stopwatch]::StartNew()
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $raw = & $makensis @nsisArgs 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    $swNsis.Stop()
    $text = (($raw | ForEach-Object { [string]$_ }) -join "`n")
    Write-Utf8NoBom $compileLog ($text + "`n")
    if ($code -ne 0 -or $text -match 'Error|error:') {
        throw "NSIS compile failed (exit $code). Log: $compileLog"
    }
    if (-not (Test-Path -LiteralPath $setupExe) -or (Get-Item -LiteralPath $setupExe).Length -le 0) {
        throw "NSIS reported success but did not produce $setupExe. Log: $compileLog"
    }
    Write-Output ("PACKAGE installer bytes={0} compile_s={1} log={2}" -f (Get-Item -LiteralPath $setupExe).Length, [Math]::Round($swNsis.Elapsed.TotalSeconds, 1), $compileLog)
    Add-Step 'installer' 'PASS'
} else {
    Add-Step 'installer' 'SKIPPED'
}

# --- 6. Steam depot folder (config-gated) -----------------------------------
$resolvedAppId = $SteamAppId
if (-not $resolvedAppId) { $resolvedAppId = $env:STEAM_APP_ID }
$resolvedDepotId = $SteamDepotId
if (-not $resolvedDepotId) { $resolvedDepotId = $env:STEAM_DEPOT_ID }
$steamConfigured = $false
$missingInputs = @()
if (-not ($resolvedAppId -and $resolvedAppId -match '^\d+$' -and [int]$resolvedAppId -gt 0)) { $missingInputs += 'STEAM_APP_ID (owner Steamworks AppID)' }
if (-not ($resolvedDepotId -and $resolvedDepotId -match '^\d+$' -and [int]$resolvedDepotId -gt 0)) { $missingInputs += 'STEAM_DEPOT_ID (owner SteamPipe depot id)' }
$missingInputs += 'Steamworks SDK + Godot 4.7.2 binding (none installed/vetted in repo)'
$missingInputs += 'partner depot-upload credentials (never committed; owner-held)'
$missingInputs += 'owner sign-off on Steam feature scope and store metadata'
$appIdFile = Join-Path $steamDir 'steam_appid.txt'
$vdfFile = Join-Path $steamDir 'steam_depot_build.vdf'
if ($missingInputs.Count -eq 0) {
    $steamConfigured = $true
    Write-Utf8NoBom $appIdFile ($resolvedAppId + "`n")
    $vdfLines = @('"depot_build"', '{', "`t`"contentroot`"`t`"$($steamDir.Replace('\','/'))`"", "`t`"files`"", "`t{")
    foreach ($name in @('KittenTower.exe', 'KittenTower.pck', 'BUILD_INFO.json', 'RELEASE_NOTES.md', 'THIRD_PARTY_NOTICES.txt')) {
        if (Test-Path -LiteralPath (Join-Path $steamDir $name)) {
            $vdfLines += "`t`t`"$name`"`t`"$name`""
        }
    }
    $vdfLines += "`t}", '}'
    Write-Utf8NoBom $vdfFile (($vdfLines -join "`n") + "`n")
    if (Test-Path -LiteralPath $blockerPath) { Remove-Item -LiteralPath $blockerPath -Force }
    Write-Output ("PACKAGE steam configured app_id={0} depot_id={1} vdf={2}" -f $resolvedAppId, $resolvedDepotId, $vdfFile)
    Add-Step 'steam_depot' 'CONFIGURED'
} else {
    foreach ($stale in @($appIdFile, $vdfFile)) { if (Test-Path -LiteralPath $stale) { Remove-Item -LiteralPath $stale -Force } }
    $blockerText = @"
# Kitten Tower - Steam depot status: EXTERNAL BLOCKER (owner inputs missing)

The Steam depot build is produced and audited at ``dist/steam/`` (KittenTower.exe,
KittenTower.pck, BUILD_INFO.json), exported from the ``Steam Windows`` preset.
No ``steam_appid.txt`` and no ``steam_depot_build.vdf`` are generated because the
following owner-only inputs are not present in this repository:

$(($missingInputs | ForEach-Object { "- $_" }) -join "`n")

The offline product is complete without Steam. No Steamworks call is faked and
no test issuer or credential is shipped. ``game/steam/steam_bridge.gd`` is a
config-gated stub that reports ``configured=false`` and fails closed until a
vetted Steamworks binding for Godot 4.7.2 is added and the owner supplies the
AppID, DepotID and partner upload credentials. See docs/OPERATIONS.md.

This note is a truthful status record, not a release approval.
"@
    Write-Utf8NoBom $blockerPath ($blockerText.Replace("`r`n", "`n") + "`n")
    Add-Step 'steam_depot' 'BLOCKED_OWNER_INPUTS'
}

$steamStatus = [ordered]@{
    configured = $steamConfigured
    external_blocked = -not $steamConfigured
    generated_at_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    depot_dir = $steamDir
    app_id = if ($steamConfigured) { [int]$resolvedAppId } else { 0 }
    depot_id = if ($steamConfigured) { [int]$resolvedDepotId } else { 0 }
    missing_inputs = $missingInputs
    appid_file_present = Test-Path -LiteralPath $appIdFile
    vdf_file_present = Test-Path -LiteralPath $vdfFile
    blocker_note = if (Test-Path -LiteralPath $blockerPath) { $blockerPath } else { '' }
    adapter_stub = 'game/steam/steam_bridge.gd'
    note = 'Steam identity, lobbies, achievements and depot upload require owner AppID/DepotID, a vetted Steamworks binding for Godot 4.7.2 and partner credentials. Offline game is unaffected.'
}
Write-Utf8NoBom (Join-Path $logDirFull 'steam_status.json') (($steamStatus | ConvertTo-Json -Depth 6) + "`n")

# --- 7. SHA-256 manifest -----------------------------------------------------
# --- 6b. macOS Universal lane (opt-in / additive; never rebuilds Windows/Steam/Linux artifacts) ---
if ($IncludeMacOS) {
    $macScript = Join-Path $PSScriptRoot 'export_macos.ps1'
    $macArgs = @{ OutputRoot = $OutputRoot; LogDir = $LogDir }
    if ($Godot) { $macArgs['Godot'] = $Godot }
    & $macScript @macArgs
    if ($LASTEXITCODE -ne 0) { throw "export_macos.ps1 failed (exit $LASTEXITCODE)." }
    Add-Step 'macos_export' 'PASS'
} else {
    Add-Step 'macos_export' 'SKIPPED'
}

$filesToHash = @()
foreach ($top in @('BUILD_INFO.json', 'STEAM_BLOCKER.md')) {
    $p = Join-Path $outputRootFull $top
    if (Test-Path -LiteralPath $p) { $filesToHash += $p }
}
foreach ($name in @(("KittenTower-{0}-windows.zip" -f $Version), ("KittenTower-{0}-linux-x86_64.zip" -f $Version), ("KittenTower-{0}-linux-server.zip" -f $Version), ("KittenTower-{0}-Setup.exe" -f $Version))) {
    $p = Join-Path $outputRootFull $name
    if (Test-Path -LiteralPath $p) { $filesToHash += $p }
}
foreach ($sub in @('windows', 'steam', 'linux', 'linux-server')) {
    $dir = Join-Path $outputRootFull $sub
    if (Test-Path -LiteralPath $dir) {
        foreach ($file in (Get-ChildItem -LiteralPath $dir -Recurse -File)) { $filesToHash += $file.FullName }
    }
}
if ($IncludeMacOS) {
    $macRoot = Join-Path $outputRootFull 'macos'
    if (Test-Path -LiteralPath $macRoot) {
        foreach ($file in (Get-ChildItem -LiteralPath $macRoot -Recurse -File)) { $filesToHash += $file.FullName }
    }
    foreach ($file in (Get-ChildItem -LiteralPath $outputRootFull -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'macOS|\.dmg$|\.pkg$' })) { $filesToHash += $file.FullName }
}
$manifestLines = @()
foreach ($file in ($filesToHash | Sort-Object { Get-RelativePath $outputRootFull $_ } -Unique)) {
    $rel = Get-RelativePath $outputRootFull $file
    if ($rel -eq 'SHA256SUMS.txt') { continue }
    $manifestLines += ("{0}  {1}" -f (Get-Sha256 $file), $rel)
}
Write-Utf8NoBom $manifestPath (($manifestLines -join "`n") + "`n")
Write-Output ("PACKAGE manifest files={0} path={1}" -f $manifestLines.Count, $manifestPath)
Add-Step 'manifest' 'PASS'

# --- 8. release audit --------------------------------------------------------
$auditPassed = $false
$auditJson = Join-Path $logDirFull 'release-audit.json'
$auditLog = Join-Path $logDirFull 'release-audit.log'
if (-not $SkipAudit) {
    $auditScript = Join-Path $PSScriptRoot 'audit_release.py'
    $auditArgs = @($auditScript, '--root', $root, '--output-root', $outputRootFull, '--version', $Version, '--json-out', $auditJson, '--log', $auditLog)
    if ($steamConfigured) { $auditArgs += '--steam-configured' }
    if ($SkipLinuxClient) { $auditArgs += '--skip-linux-client' }
    if ($SkipServer) { $auditArgs += '--skip-server' }
    if ($SkipInstaller) { $auditArgs += '--skip-installer' }
    if ($NoOwnerCatRequirement) { $auditArgs += @('--no-require-owner-cat-assets', '--no-require-owner-skins') }
    if ($IncludeMacOS) { $auditArgs += '--include-macos' }
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    Invoke-PyScript $auditArgs
    $auditCode = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($auditCode -ne 0) {
        throw "Release audit failed (exit $auditCode). See $auditLog"
    }
    $auditPassed = $true
    Add-Step 'audit' 'PASS'
} else {
    Add-Step 'audit' 'SKIPPED'
}

# --- 9. summary --------------------------------------------------------------
$sw.Stop()
$summary = [ordered]@{
    version = $Version
    output_root = $outputRootFull
    log_dir = $logDirFull
    started_at_utc = $startedUtc
    finished_at_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    duration_s = [Math]::Round($sw.Elapsed.TotalSeconds, 1)
    steam_configured = $steamConfigured
    audit_passed = $auditPassed
    installer_skipped = [bool]$SkipInstaller
    server_skipped = [bool]$SkipServer
    macos_included = [bool]$IncludeMacOS
    owner_cat_assets_required = -not [bool]$NoOwnerCatRequirement
    steps = $steps
    artifacts = [ordered]@{
        windows_exe = Join-Path $winDir 'KittenTower.exe'
        windows_pck = Join-Path $winDir 'KittenTower.pck'
        steam_exe = Join-Path $steamDir 'KittenTower.exe'
        steam_pck = Join-Path $steamDir 'KittenTower.pck'
        linux_exe = if (-not $SkipLinuxClient) { Join-Path $linuxDir 'KittenTower.x86_64' } else { '' }
        linux_pck = if (-not $SkipLinuxClient) { Join-Path $linuxDir 'KittenTower.pck' } else { '' }
        server_exe = if (-not $SkipServer) { Join-Path $serverDir 'KittenTowerServer.x86_64' } else { '' }
        server_pck = if (-not $SkipServer) { Join-Path $serverDir 'KittenTowerServer.pck' } else { '' }
        portable_zip = $portableZip
        linux_zip = if (-not $SkipLinuxClient) { $linuxZip } else { '' }
        server_zip = if (-not $SkipServer) { $serverZip } else { '' }
        installer = if (-not $SkipInstaller) { $setupExe } else { '' }
        manifest = $manifestPath
        build_info = $buildInfoPath
        steam_blocker = if (Test-Path -LiteralPath $blockerPath) { $blockerPath } else { '' }
        audit_log = $auditLog
        audit_json = $auditJson
    }
    next_step = 'Run tools/clean_install.ps1 against the installer/ZIP (clean install + offscreen --qa-smoke + save preservation).'
}
Write-Utf8NoBom (Join-Path $logDirFull 'release_summary.json') (($summary | ConvertTo-Json -Depth 8) + "`n")
Write-Output ("PACKAGE COMPLETE version={0} duration_s={1} audit={2} steam_configured={3}" -f $Version, $summary.duration_s, $(if ($auditPassed) { 'PASS' } elseif ($SkipAudit) { 'SKIPPED' } else { 'FAIL' }), $steamConfigured)
exit 0
