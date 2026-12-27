# Kitten Tower - release export (Windows Portable, Steam Windows, Linux Desktop, Linux Server).
#
# Usage (from anywhere):
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\export_release.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\export_release.ps1 -OutputRoot dist\coop\stage -SkipServer
#
# Exports from root export_presets.cfg into <OutputRoot>\windows, \steam and
# \linux-server, validating exit codes, logs and produced artifacts. Fails
# loudly when the project is not bootable yet (missing main scene) or export
# templates are absent. Export logs go to <LogDir>\export-<preset>.log.
#
# Exit 0 only when every requested preset exported cleanly.

[CmdletBinding()]
param(
    [string]$OutputRoot = 'dist',
    [string]$LogDir = 'redo-state/coop',
    [string[]]$Presets = @('Windows Portable', 'Steam Windows', 'Linux Desktop', 'Linux Server'),
    [switch]$SkipLinuxClient,
    [switch]$SkipServer,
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

function Strip-Ansi([string]$Line) {
    $esc = [char]27
    return ($Line -replace ([regex]::Escape($esc) + '\[[0-9;]*[A-Za-z]'), '')
}

$outputRootFull = Resolve-FullPath $OutputRoot
$logDirFull = Resolve-FullPath $LogDir
New-Item -ItemType Directory -Force -Path $outputRootFull, $logDirFull | Out-Null

# --- preflight: engine, project, presets, templates -------------------------
if (-not $Godot) {
    if ($env:GODOT_BIN) {
        $Godot = $env:GODOT_BIN
    } else {
        $console = Join-Path $root 'tools\engine\Godot_v4.7.2-stable_win64_console.exe'
        if (-not (Test-Path -LiteralPath $console)) {
            $console = Join-Path $root 'Godot_v4.7.2-stable_win64_console.exe'
        }
        if (Test-Path -LiteralPath $console) {
            $Godot = $console
        } else {
            $cmd = Get-Command godot -ErrorAction SilentlyContinue
            if ($cmd) { $Godot = $cmd.Source }
        }
    }
}
if (-not $Godot -or -not (Test-Path -LiteralPath $Godot)) {
    throw "Godot console executable not found. Pass -Godot <path> or set GODOT_BIN."
}
$Godot = [IO.Path]::GetFullPath($Godot)

$projectFile = Join-Path $root 'project.godot'
if (-not (Test-Path -LiteralPath $projectFile)) { throw "project.godot not found at $root" }
$projectText = [IO.File]::ReadAllText($projectFile)
$mainScene = ''
if ($projectText -match 'run/main_scene="res://([^"]+)"') { $mainScene = $Matches[1] }
if (-not $mainScene) { throw 'project.godot has no run/main_scene; cannot export yet.' }
$mainSceneFile = Join-Path $root ($mainScene -replace '/', '\')
if (-not (Test-Path -LiteralPath $mainSceneFile)) {
    throw "Project main scene res://$mainScene is missing on disk. The game is not bootable yet; finish the boot scene before exporting."
}

$presetsFile = Join-Path $root 'export_presets.cfg'
if (-not (Test-Path -LiteralPath $presetsFile)) { throw 'export_presets.cfg is missing.' }
$presetBytes = [IO.File]::ReadAllBytes($presetsFile)
if ($presetBytes.Length -ge 3 -and $presetBytes[0] -eq 0xEF -and $presetBytes[1] -eq 0xBB -and $presetBytes[2] -eq 0xBF) {
    throw 'export_presets.cfg has a UTF-8 BOM; Godot 4.7.2 then ignores all presets. Save it without a BOM.'
}
$presetText = [IO.File]::ReadAllText($presetsFile)

$templatesDir = Join-Path $env:APPDATA 'Godot\export_templates\4.7.2.stable'
if (-not (Test-Path -LiteralPath $templatesDir)) {
    throw "Godot 4.7.2 export templates not found at $templatesDir. Install them before exporting."
}
$templateFiles = @{
    'Windows Portable' = 'windows_release_x86_64.exe'
    'Steam Windows' = 'windows_release_x86_64.exe'
    'Linux Desktop' = 'linux_release.x86_64'
    'Linux Server' = 'linux_release.x86_64'
}
$artifactMap = @{
    'Windows Portable' = @{ Sub = 'windows'; Exe = 'KittenTower.exe'; Pck = 'KittenTower.pck' }
    'Steam Windows' = @{ Sub = 'steam'; Exe = 'KittenTower.exe'; Pck = 'KittenTower.pck' }
    'Linux Desktop' = @{ Sub = 'linux'; Exe = 'KittenTower.x86_64'; Pck = 'KittenTower.pck' }
    'Linux Server' = @{ Sub = 'linux-server'; Exe = 'KittenTowerServer.x86_64'; Pck = 'KittenTowerServer.pck' }
}

$requested = @()
foreach ($preset in $Presets) {
    if ($SkipLinuxClient -and $preset -eq 'Linux Desktop') { continue }
    if ($SkipServer -and $preset -eq 'Linux Server') { continue }
    if (-not $artifactMap.ContainsKey($preset)) { throw "Unknown preset '$preset'." }
    if ($presetText -notmatch ('(?m)^name="' + [regex]::Escape($preset) + '"')) {
        throw "Preset '$preset' is not defined in export_presets.cfg."
    }
    $tpl = Join-Path $templatesDir $templateFiles[$preset]
    if (-not (Test-Path -LiteralPath $tpl)) { throw "Export template missing for '$preset': $tpl" }
    $requested += $preset
}
if ($requested.Count -eq 0) { throw 'No presets requested.' }

Write-Output ("EXPORT start project={0} output={1} presets={2}" -f $root, $outputRootFull, ($requested -join ', '))
$records = @()
$sw = [System.Diagnostics.Stopwatch]::StartNew()

foreach ($preset in $requested) {
    $info = $artifactMap[$preset]
    $destDir = Join-Path $outputRootFull $info.Sub
    New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    $destExe = Join-Path $destDir $info.Exe
    $destPck = Join-Path $destDir $info.Pck
    foreach ($stale in @($destExe, $destPck)) {
        if (Test-Path -LiteralPath $stale) { Remove-Item -LiteralPath $stale -Force }
    }
    $slug = ($preset -replace '[^A-Za-z0-9]+', '-').Trim('-')
    $logPath = Join-Path $logDirFull ("export-$slug.log")

    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $raw = & $Godot --headless --path $root --export-release $preset $destExe 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    $lines = @()
    $errorLines = @()
    foreach ($item in $raw) {
        $line = Strip-Ansi ([string]$item)
        $lines += $line
        if ($line -match 'SCRIPT ERROR:|(^|\s)ERROR:') { $errorLines += $line }
    }
    Write-Utf8NoBom $logPath (($lines -join "`n") + "`n")

    if ($code -ne 0) {
        throw "Export failed for preset '$preset' (exit $code). Log: $logPath"
    }
    if ($errorLines.Count -gt 0) {
        throw "Export for '$preset' printed errors: $($errorLines[0]). Log: $logPath"
    }
    if (-not (Test-Path -LiteralPath $destExe) -or (Get-Item -LiteralPath $destExe).Length -le 0) {
        throw "Export for '$preset' reported success but did not produce $destExe. Log: $logPath"
    }
    if (-not (Test-Path -LiteralPath $destPck) -or (Get-Item -LiteralPath $destPck).Length -le 0) {
        throw "Export for '$preset' did not produce the PCK at $destPck (expected separate PCK). Log: $logPath"
    }
    $exeItem = Get-Item -LiteralPath $destExe
    $pckItem = Get-Item -LiteralPath $destPck
    $rec = [ordered]@{
        preset = $preset
        exe = $destExe
        exe_bytes = $exeItem.Length
        pck = $destPck
        pck_bytes = $pckItem.Length
        log = $logPath
        exported_at_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
    $records += $rec
    Write-Output ("EXPORT PASS preset={0} exe_bytes={1} pck_bytes={2} log={3}" -f $preset, $exeItem.Length, $pckItem.Length, $logPath)
}

$sw.Stop()
$summary = [ordered]@{
    output_root = $outputRootFull
    project_root = $root
    godot = $Godot
    presets = $requested
    duration_s = [Math]::Round($sw.Elapsed.TotalSeconds, 1)
    finished_at_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    artifacts = $records
}
Write-Utf8NoBom (Join-Path $logDirFull 'export_summary.json') (($summary | ConvertTo-Json -Depth 6) + "`n")
Write-Output ("EXPORT ALL PASS presets={0} duration_s={1}" -f $records.Count, $summary.duration_s)
exit 0
