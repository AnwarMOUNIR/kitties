# Kitten Tower - macOS Universal export + structural/PCK audit (reproducible on Windows).
#
# Usage:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\export_macos.ps1
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\export_macos.ps1 -VerifyOnly
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\export_macos.ps1 -OutputRoot dist -LogDir redo-state\coop
#
# What it does:
#   1. preflight: Godot 4.7.2 console exe, project.godot ETC2/ASTC import setting
#      (required by Godot for universal/arm64 export), smooth macOS universal
#      export template (macos.zip), macOS preset in export_presets.cfg
#      (icon = res://assets/icons/icon.icns), assets/icons/icon.icns present.
#   2. optional `--headless --import` (imports the .icns / refreshes imports).
#   3. `--headless --export-release "macOS Universal" <OutputRoot>\macos\KittenTower.zip`
#      (Godot writes the .app inside a zip on Windows; zip preserves the 0755
#      executable bit; raw .app on Windows does not - use the zip).
#   4. tools\audit_macos.py: bundle structure / Info.plist / Universal 2 Mach-O
#      (x86_64+arm64) / 0755 exec bit in zip / custom icon / PCK content audit
#      (client profile + owner cat body/skins) / owner body SHA-256 provenance /
#      raw token scan. Plus standalone audit_pck.py log for the extracted PCK.
#   5. writes mac-export.log, mac-import.log, mac-audit.log/.json,
#      pck-audit-macos.log/.json, mac-export-summary.json in <LogDir>.
#
# Honest limits: the exported app is UNSIGNED (codesign disabled at export; the
# lead signs externally with rcodesign and builds .pkg/.dmg). macOS runtime is
# NOT verified here (no Mac host) - structure/PCK/provenance only; a Mac user
# must launch it before runtime-on-Mac can be claimed.
#
# Exit 0 only when export (unless -VerifyOnly) and both audits pass.

[CmdletBinding()]
param(
    [string]$OutputRoot = 'dist',
    [string]$LogDir = 'redo-state/coop',
    [string]$Godot = '',
    [switch]$SkipImport,
    [switch]$VerifyOnly,
    [string]$ZipPath = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$logDirFull = if ([IO.Path]::IsPathRooted($LogDir)) { [IO.Path]::GetFullPath($LogDir) } else { [IO.Path]::GetFullPath((Join-Path $root $LogDir)) }
New-Item -ItemType Directory -Force -Path $logDirFull | Out-Null

function Write-Utf8NoBom([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

function Strip-Ansi([string]$Line) {
    $esc = [char]27
    return ($Line -replace ([regex]::Escape($esc) + '\[[0-9;]*[A-Za-z]'), '')
}

$outputRootFull = if ([IO.Path]::IsPathRooted($OutputRoot)) { [IO.Path]::GetFullPath($OutputRoot) } else { [IO.Path]::GetFullPath((Join-Path $root $OutputRoot)) }
$macDir = Join-Path $outputRootFull 'macos'
$dest = if ($ZipPath) { if ([IO.Path]::IsPathRooted($ZipPath)) { [IO.Path]::GetFullPath($ZipPath) } else { [IO.Path]::GetFullPath((Join-Path $root $ZipPath)) } } else { Join-Path $macDir 'KittenTower.zip' }
$pckExtract = Join-Path $outputRootFull 'coop\mac-audit\KittenTower.pck'

Write-Output ("MAC_EXPORT start mode={0} root={1} dest={2}" -f $(if ($VerifyOnly) { 'verify-only' } else { 'export' }), $root, $dest)

# --- preflight ---------------------------------------------------------------
if (-not $VerifyOnly) {
    if (-not $Godot) {
        if ($env:GODOT_BIN) { $Godot = $env:GODOT_BIN }
        else {
            $c = Join-Path $root 'tools\engine\Godot_v4.7.2-stable_win64_console.exe'
            if (-not (Test-Path -LiteralPath $c)) { $c = Join-Path $root 'Godot_v4.7.2-stable_win64_console.exe' }
            if (Test-Path -LiteralPath $c) { $Godot = $c }
        }
    }
    if (-not $Godot -or -not (Test-Path -LiteralPath $Godot)) { throw 'Godot console executable not found. Pass -Godot <path> or set GODOT_BIN.' }
    $Godot = [IO.Path]::GetFullPath($Godot)

    $projectFile = Join-Path $root 'project.godot'
    if (-not (Test-Path -LiteralPath $projectFile)) { throw "project.godot not found at $root" }
    $pt = [IO.File]::ReadAllText($projectFile)
    if ($pt -notmatch 'textures/vram_compression/import_etc2_astc=true') {
        throw 'Godot requires rendering/textures/vram_compression/import_etc2_astc=true in project.godot for universal/arm64 macOS export. Add it under [rendering] (next to import_s3tc_bptc=true) and re-run.'
    }
    $presetsFile = Join-Path $root 'export_presets.cfg'
    if (-not (Test-Path -LiteralPath $presetsFile)) { throw 'export_presets.cfg missing.' }
    $pb = [IO.File]::ReadAllBytes($presetsFile)
    if ($pb.Length -ge 3 -and $pb[0] -eq 0xEF -and $pb[1] -eq 0xBB -and $pb[2] -eq 0xBF) { throw 'export_presets.cfg has a UTF-8 BOM; Godot ignores all presets.' }
    $presetText = [IO.File]::ReadAllText($presetsFile)
    if ($presetText -notmatch '(?m)^name="macOS Universal"') { throw 'Preset "macOS Universal" not defined in export_presets.cfg.' }
    if ($presetText -notmatch '(?m)^platform="macOS"') { throw 'macOS preset has wrong platform (expected "macOS").' }
    if ($presetText -notmatch 'application/icon="res://assets/icons/icon\.icns"') { throw 'macOS preset application/icon is not res://assets/icons/icon.icns.' }
    $tplDir = Join-Path $env:APPDATA 'Godot\export_templates\4.7.2.stable'
    $tpl = Join-Path $tplDir 'macos.zip'
    if (-not (Test-Path -LiteralPath $tpl)) { throw "macOS export template not found at $tpl (see tools\mac_fetch_template.py)." }
    $icon = Join-Path $root 'assets\icons\icon.icns'
    if (-not (Test-Path -LiteralPath $icon)) { throw 'assets\icons\icon.icns missing; the preset expects the custom icon.' }
    if (-not (Test-Path -LiteralPath $macDir)) { New-Item -ItemType Directory -Force -Path $macDir | Out-Null }
    foreach ($stale in @($dest)) { if (Test-Path -LiteralPath $stale) { Remove-Item -LiteralPath $stale -Force } }

    # --- optional import -----------------------------------------------------
    if (-not $SkipImport) {
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $impRaw = & $Godot --headless --path $root --import 2>&1
        $impCode = $LASTEXITCODE
        $ErrorActionPreference = $prevEap
        $impLines = @()
        $impErrors = @()
        foreach ($item in $impRaw) {
            $line = Strip-Ansi ([string]$item)
            $impLines += $line
            if ($line -match 'SCRIPT ERROR:|(^|\s)ERROR:') { $impErrors += $line }
        }
        Write-Utf8NoBom (Join-Path $logDirFull 'mac-import.log') (($impLines -join "`n") + "`n")
        if ($impCode -ne 0 -or $impErrors.Count -gt 0) { throw "Import failed (exit $impCode): $($impErrors | Select-Object -First 1). Log: $(Join-Path $logDirFull 'mac-import.log')" }
        Write-Output 'MAC_EXPORT import PASS'
    }

    # --- export --------------------------------------------------------------
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $exportRaw = & $Godot --headless --path $root --export-release 'macOS Universal' $dest 2>&1
    $exportCode = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    $lines = @()
    $errLines = @()
    foreach ($item in $exportRaw) {
        $line = Strip-Ansi ([string]$item)
        $lines += $line
        if ($line -match 'SCRIPT ERROR:|(^|\s)ERROR:') { $errLines += $line }
    }
    $exportLog = Join-Path $logDirFull 'mac-export.log'
    Write-Utf8NoBom $exportLog (($lines -join "`n") + "`n")
    if ($exportCode -ne 0) { throw "macOS export failed (exit $exportCode). Log: $exportLog" }
    if ($errLines.Count -gt 0) { throw "macOS export printed errors: $($errLines[0]). Log: $exportLog" }
    if (-not (Test-Path -LiteralPath $dest) -or (Get-Item -LiteralPath $dest).Length -le 0) { throw "macOS export reported success but produced no zip at $dest. Log: $exportLog" }
    Write-Output ("MAC_EXPORT export PASS bytes={0} zip={1} log={2}" -f (Get-Item -LiteralPath $dest).Length, $dest, $exportLog)
} else {
    if (-not (Test-Path -LiteralPath $dest)) { throw "-VerifyOnly: zip not found: $dest" }
    Write-Output ("MAC_EXPORT verify-only: {0}" -f $dest)
}

# --- audits ------------------------------------------------------------------
function Invoke-Py([string[]]$PyArgs) {
    if (Get-Command py -ErrorAction SilentlyContinue) {
        & py -3 @PyArgs
    } else {
        & python @PyArgs
    }
}

$auditPy = Join-Path $PSScriptRoot 'audit_macos.py'
$auditArgs = @($auditPy, '--root', $root, '--zip', $dest, '--extract-pck', $pckExtract,
    '--json-out', (Join-Path $logDirFull 'mac-audit.json'), '--log', (Join-Path $logDirFull 'mac-audit.log'))
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
Invoke-Py $auditArgs
$macAuditCode = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($macAuditCode -ne 0) { throw "macOS audit failed (exit $macAuditCode). See $(Join-Path $logDirFull 'mac-audit.log')" }

$pckArgs = @((Join-Path $PSScriptRoot 'audit_pck.py'), '--root', $root, '--profile', 'client', '--pck', $pckExtract,
    '--require-owner-cat-assets', '--require-owner-skins',
    '--json-out', (Join-Path $logDirFull 'pck-audit-macos.json'), '--log', (Join-Path $logDirFull 'pck-audit-macos.log'))
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
Invoke-Py $pckArgs > $null
$pckAuditCode = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($pckAuditCode -ne 0) { throw "macOS PCK audit failed (exit $pckAuditCode). See $(Join-Path $logDirFull 'pck-audit-macos.log')" }

$auditJson = Get-Content -LiteralPath (Join-Path $logDirFull 'mac-audit.json') -Raw | ConvertFrom-Json
$summary = [ordered]@{
    generated_at_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    zip = $dest
    zip_bytes = (Get-Item -LiteralPath $dest).Length
    zip_sha256 = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToLowerInvariant()
    bundle_name = $auditJson.bundle_name
    executable = $auditJson.executable
    executable_mode = $auditJson.executable_mode
    macho_slices = $auditJson.macho_slices
    pck_member = $auditJson.pck_member
    pck_bytes = $auditJson.pck_bytes
    pck_sha256 = $auditJson.pck_sha256
    bundle_id = $auditJson.bundle_identifier
    version = $auditJson.short_version
    icon_matches_source = $auditJson.icon_matches_source
    owner_body_matches_legacy = $auditJson.kitten_body_matches_legacy
    runtime_on_macos = $auditJson.runtime_on_macos
    codesign = $auditJson.codesign
    mac_audit_pass = [bool]$auditJson.pass
    pck_audit_pass = ($pckAuditCode -eq 0)
    logs = [ordered]@{
        mac_audit_log = (Join-Path $logDirFull 'mac-audit.log')
        mac_audit_json = (Join-Path $logDirFull 'mac-audit.json')
        pck_audit_log = (Join-Path $logDirFull 'pck-audit-macos.log')
        pck_audit_json = (Join-Path $logDirFull 'pck-audit-macos.json')
        mac_export_log = (Join-Path $logDirFull 'mac-export.log')
    }
}
Write-Utf8NoBom (Join-Path $logDirFull 'mac-export-summary.json') (($summary | ConvertTo-Json -Depth 8) + "`n")
Write-Output ("MAC_EXPORT PASS zip={0} bytes={1} sha256={2} bundle='{3}' pck_sha256={4}" -f $dest, $summary.zip_bytes, $summary.zip_sha256, $summary.bundle_name, $summary.pck_sha256)
exit 0
