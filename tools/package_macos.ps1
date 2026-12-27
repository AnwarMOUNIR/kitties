# Kitten Tower - finalize the macOS lane into the release manifest/BUILD_INFO/audit.
#
# Use after the lead has signed/packaged the macOS artifacts (pkg + top-level zip):
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\package_macos.ps1
#
# It does NOT rebuild Windows/Steam/Linux artifacts. It:
#   1. syncs root RELEASE_NOTES.md / THIRD_PARTY_NOTICES.txt into dist\windows,
#      dist\steam and dist\macos (loose doc copies only; binaries/ZIPs/installer untouched)
#   2. audits the final signed zip (tools\audit_macos.py -> mac-audit-final.log/.json)
#      and the flat .pkg (tools\audit_macos_pkg.py -> mac-pkg-audit.log/.json)
#   3. writes the `macos` block into dist\BUILD_INFO.json (+ windows/steam/linux-server copies)
#   4. rewrites dist\SHA256SUMS.txt for every shipped file: top-level artifacts,
#      windows/, steam/, linux-server/, macos/ (staging reference + docs) and the
#      final macOS pkg/zip; verifies Windows/Steam/Linux binary hashes are unchanged
#      from the previous manifest
#   5. runs audit_release.py --include-macos and refreshes release-audit.log/.json
#   6. writes mac-release-finalize-summary.json
#
# Honest limits: ad-hoc signed, NOT Developer ID / NOT notarized; runtime on
# macOS is UNVERIFIED (no Mac host). The DMG is optional and not required here.

[CmdletBinding()]
param(
    [string]$OutputRoot = 'dist',
    [string]$LogDir = 'redo-state/coop',
    [string]$Version = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Version) {
    $projectFile = Join-Path $root 'project.godot'
    if (Test-Path -LiteralPath $projectFile) {
        $pt = [IO.File]::ReadAllText($projectFile)
        if ($pt -match 'config/version="([^"]+)"') { $Version = $Matches[1] }
    }
}
if (-not $Version) { $Version = '0.1.2' }

function Invoke-Py([string[]]$PyArgs) {
    if (Get-Command py -ErrorAction SilentlyContinue) {
        & py -3 @PyArgs
    } else {
        & python @PyArgs
    }
}
function Full([string]$p) { if ([IO.Path]::IsPathRooted($p)) { [IO.Path]::GetFullPath($p) } else { [IO.Path]::GetFullPath((Join-Path $root $p)) } }
$out = Full $OutputRoot
$log = Full $LogDir
New-Item -ItemType Directory -Force -Path $log | Out-Null
function Write-Utf8NoBom([string]$Path, [string]$Text) {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}
function Sha([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Rel([string]$Path) { $Path.Substring($out.Length).TrimStart('\').Replace('\', '/') }

$pkgZip = Join-Path $out "KittenTower-$Version-macOS-universal.zip"
$pkgFile = Join-Path $out "KittenTower-$Version-macOS-universal.pkg"
$stageZip = Join-Path $out 'macos\KittenTower.zip'
foreach ($need in @($pkgZip, $pkgFile, $stageZip)) { if (-not (Test-Path -LiteralPath $need)) { throw "Required macOS artifact missing: $need" } }

Write-Output ("MAC_PACKAGE start version={0} output={1}" -f $Version, $out)

# --- 1. sync loose doc copies ---------------------------------------------------
$docs = @('RELEASE_NOTES.md', 'THIRD_PARTY_NOTICES.txt')
$synced = @()
foreach ($doc in $docs) {
    $src = Join-Path $root $doc
    if (-not (Test-Path -LiteralPath $src)) { continue }
    $srcHash = Sha $src
    foreach ($dir in @('windows', 'steam', 'linux', 'macos')) {
        $dstDir = Join-Path $out $dir
        if (-not (Test-Path -LiteralPath $dstDir) -and $dir -ne 'macos') { continue }
        if (-not (Test-Path -LiteralPath $dstDir)) { New-Item -ItemType Directory -Force -Path $dstDir | Out-Null }
        $dst = Join-Path $dstDir $doc
        $old = if (Test-Path -LiteralPath $dst) { Sha $dst } else { '' }
        if ($old -ne $srcHash) { Copy-Item -LiteralPath $src -Destination $dst -Force; $synced += (Rel $dst) }
    }
}
Write-Output ("MAC_PACKAGE notes_synced=" + ($(if ($synced.Count) { $synced -join ',' } else { 'none (already current)' })))

# --- 2. audits -------------------------------------------------------------------
$auditMac = Join-Path $PSScriptRoot 'audit_macos.py'
$auditPkg = Join-Path $PSScriptRoot 'audit_macos_pkg.py'
$pre = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
Invoke-Py @($auditMac, '--root', $root, '--zip', $pkgZip, '--version', $Version, '--extract-pck', (Join-Path $out 'coop\mac-audit\KittenTower-final.pck'), '--json-out', (Join-Path $log 'mac-audit-final.json'), '--log', (Join-Path $log 'mac-audit-final.log'))
$codeA = $LASTEXITCODE
if ($codeA -eq 0) {
    Invoke-Py @($auditPkg, '--root', $root, '--pkg', $pkgFile, '--zip', $pkgZip, '--version', $Version, '--extract-pck', (Join-Path $out 'coop\mac-audit\KittenTower-pkg.pck'), '--json-out', (Join-Path $log 'mac-pkg-audit.json'), '--log', (Join-Path $log 'mac-pkg-audit.log'))
    $codeB = $LASTEXITCODE
} else { $codeB = 99 }
$ErrorActionPreference = $pre
if ($codeA -ne 0 -or $codeB -ne 0) { throw "macOS audits failed (zip exit $codeA, pkg exit $codeB). See $log\mac-audit-final.log and mac-pkg-audit.log" }
$zipAudit = Get-Content -LiteralPath (Join-Path $log 'mac-audit-final.json') -Raw | ConvertFrom-Json
$pkgAudit = Get-Content -LiteralPath (Join-Path $log 'mac-pkg-audit.json') -Raw | ConvertFrom-Json

# --- 3. BUILD_INFO macos block + copies -----------------------------------------
$biPath = Join-Path $out 'BUILD_INFO.json'
$bi = Get-Content -LiteralPath $biPath -Raw | ConvertFrom-Json
$macBlock = [ordered]@{
    enabled = $true
    lane = 'macOS Universal (arm64 + x86_64)'
    bundle = 'KittenTower.app'
    bundle_identifier = 'com.kittentower.game'
    version = $Version
    renamed_from = 'Kitten Tower.app (Godot export project name; renamed + Info.plist patched by lead)'
    signed = 'ad-hoc'
    signed_by = 'rcodesign 0.29.0 (lead, post-export; both universal slices)'
    notarized = $false
    runtime_on_macos = 'unverified_no_mac_host'
    min_macos = [ordered]@{ arm64 = '11.00'; x86_64 = '10.15' }
    install_location = '/Applications'
    host_architectures = @('x86_64', 'arm64')
    staging_unsigned_zip = [ordered]@{ path = 'macos/KittenTower.zip'; bytes = (Get-Item -LiteralPath $stageZip).Length; sha256 = (Sha $stageZip) }
    pkg = [ordered]@{ path = (Split-Path -Leaf $pkgFile); bytes = (Get-Item -LiteralPath $pkgFile).Length; sha256 = (Sha $pkgFile); builder = 'embala 0.17.1 (native flat XAR pkg)' }
    zip = [ordered]@{ path = (Split-Path -Leaf $pkgZip); bytes = (Get-Item -LiteralPath $pkgZip).Length; sha256 = (Sha $pkgZip); contents = 'KittenTower.app + Install KittenTower.command + READ-ME-Mac.txt' }
    pck_sha256 = $zipAudit.pck_sha256
    pck_bytes = $zipAudit.pck_bytes
    install_command_sha256 = (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'mac_support\Install KittenTower.command') -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash.ToLowerInvariant()
    audits = [ordered]@{ mac_audit = 'PASS'; pkg_audit = 'PASS'; pck_audit = 'PASS' }
    notes = 'Ad-hoc signed, not Developer ID / not notarized; Gatekeeper first-launch warning expected. .pkg installs to /Applications and runs preinstall (pkill) + postinstall (clear quarantine, re-sign ad-hoc, touch); zip includes Install KittenTower.command + READ-ME-Mac.txt. Runtime on macOS is UNVERIFIED in this build environment (no Mac host).'
}
$bi | Add-Member -NotePropertyName 'macos' -NotePropertyValue $macBlock -Force
if ($bi.presets -notcontains 'macOS Universal') { $bi.presets = @($bi.presets) + 'macOS Universal' }
$biJson = ($bi | ConvertTo-Json -Depth 12) + "`n"
foreach ($biDir in @('', 'windows', 'steam', 'linux', 'linux-server')) {
    if ($biDir -and -not (Test-Path -LiteralPath (Join-Path $out $biDir))) { continue }
    $dst = if ($biDir) { Join-Path (Join-Path $out $biDir) 'BUILD_INFO.json' } else { $biPath }
    Write-Utf8NoBom $dst $biJson
}

# --- 4. SHA256SUMS.txt ----------------------------------------------------------
$oldManifest = @{}
$manifestPath = Join-Path $out 'SHA256SUMS.txt'
if (Test-Path -LiteralPath $manifestPath) {
    foreach ($line in Get-Content -LiteralPath $manifestPath) {
        if ($line -match '^([a-f0-9]{64})  (.+)$') { $oldManifest[$Matches[2]] = $Matches[1] }
    }
}
$files = @()
foreach ($top in @('BUILD_INFO.json', 'STEAM_BLOCKER.md')) {
    $p = Join-Path $out $top; if (Test-Path -LiteralPath $p) { $files += $p }
}
foreach ($f in (Get-ChildItem -LiteralPath $out -File | Where-Object { $_.Name -match '^KittenTower-|macOS|\.pkg$|\.dmg$' })) { $files += $f.FullName }
foreach ($sub in @('windows', 'steam', 'linux', 'linux-server', 'macos')) {
    $dir = Join-Path $out $sub
    if (Test-Path -LiteralPath $dir) { foreach ($f in (Get-ChildItem -LiteralPath $dir -Recurse -File)) { $files += $f.FullName } }
}
$files = $files | Sort-Object -Unique
$relSet = @{}
foreach ($f in $files) { $relSet[(Rel $f)] = Sha $f }
$oldBinaries = @('windows/KittenTower.exe', 'windows/KittenTower.pck', 'steam/KittenTower.exe', 'steam/KittenTower.pck', 'linux-server/KittenTowerServer.x86_64', 'linux-server/KittenTowerServer.pck', "KittenTower-$Version-windows.zip", "KittenTower-$Version-linux-server.zip", "KittenTower-$Version-Setup.exe")
if (Test-Path -LiteralPath (Join-Path $out 'linux\KittenTower.x86_64')) {
    $oldBinaries += @('linux/KittenTower.x86_64', 'linux/KittenTower.pck', "KittenTower-$Version-linux-x86_64.zip")
}
$binPreserved = [ordered]@{}
foreach ($b in $oldBinaries) {
    $now = if ($relSet.ContainsKey($b)) { $relSet[$b] } else { '' }
    $was = if ($oldManifest.ContainsKey($b)) { $oldManifest[$b] } else { '' }
    $binPreserved[$b] = ($now -ne '' -and $now -eq $was)
    if ($now -eq '' -or $now -ne $was) { throw "Existing binary hash changed or missing for $b (was $was now $now) - aborting manifest update." }
}
$lines = @()
foreach ($rel in ($relSet.Keys | Sort-Object)) { $lines += ("{0}  {1}" -f $relSet[$rel], $rel) }
Write-Utf8NoBom $manifestPath (($lines -join "`n") + "`n")
Write-Output ("MAC_PACKAGE manifest entries={0} windows_steam_linux_binaries_unchanged={1}" -f $lines.Count, (($binPreserved.Values | Where-Object { -not $_ }).Count -eq 0))

# --- 5. release audit (--include-macos) -----------------------------------------
$auditRel = Join-Path $PSScriptRoot 'audit_release.py'
$relArgs = @($auditRel, '--root', $root, '--output-root', $out, '--version', $Version, '--include-macos',
    '--json-out', (Join-Path $log 'release-audit.json'), '--log', (Join-Path $log 'release-audit.log'))
$pre = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
Invoke-Py $relArgs
$codeR = $LASTEXITCODE
$ErrorActionPreference = $pre
if ($codeR -ne 0) { throw "audit_release.py --include-macos failed (exit $codeR). See $log\release-audit.log" }
$relAudit = Get-Content -LiteralPath (Join-Path $log 'release-audit.json') -Raw | ConvertFrom-Json

# --- 6. summary -----------------------------------------------------------------
$summary = [ordered]@{
    generated_at_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    version = $Version
    output_root = $out
    pkg = [ordered]@{ path = $pkgFile; bytes = (Get-Item -LiteralPath $pkgFile).Length; sha256 = (Sha $pkgFile) }
    zip = [ordered]@{ path = $pkgZip; bytes = (Get-Item -LiteralPath $pkgZip).Length; sha256 = (Sha $pkgZip) }
    staging_zip = [ordered]@{ path = $stageZip; bytes = (Get-Item -LiteralPath $stageZip).Length; sha256 = (Sha $stageZip) }
    pck_sha256 = $zipAudit.pck_sha256
    bundle = $zipAudit.bundle_name
    pkg_bundle = $pkgAudit.payload_app
    signed = 'ad-hoc'
    notarized = $false
    runtime_on_macos = 'unverified_no_mac_host'
    min_macos = [ordered]@{ arm64 = '11.00'; x86_64 = '10.15' }
    docs_synced = $synced
    manifest_entries = $lines.Count
    manifest_sha256 = (Sha $manifestPath)
    build_info_sha256 = (Sha $biPath)
    existing_binaries_unchanged = $binPreserved
    audits = [ordered]@{ mac_audit = $zipAudit.pass; pkg_audit = $pkgAudit.pass; release_audit = $relAudit.pass; release_violations = $relAudit.violations.Count; release_warnings = $relAudit.warnings.Count }
    logs = [ordered]@{ mac_audit = (Join-Path $log 'mac-audit-final.log'); pkg_audit = (Join-Path $log 'mac-pkg-audit.log'); release_audit = (Join-Path $log 'release-audit.log') }
}
Write-Utf8NoBom (Join-Path $log 'mac-release-finalize-summary.json') (($summary | ConvertTo-Json -Depth 10) + "`n")
Write-Output ("MAC_PACKAGE PASS pkg={0} pkg_sha256={1} zip={2} zip_sha256={3} pck_sha256={4} manifest_entries={5} audit=PASS warnings={6}" -f $summary.pkg.bytes, $summary.pkg.sha256, $summary.zip.bytes, $summary.zip.sha256, $summary.pck_sha256, $lines.Count, $relAudit.warnings.Count)
exit 0
