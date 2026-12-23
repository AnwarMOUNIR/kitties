# Kitten Tower - clean-install verification.
#
# Installs the NSIS installer's /TEST fixture build into a fresh directory under
# an isolated user profile, launches the ACTUAL installed executable offscreen
# (window positioned at -2000,-2000, Dummy audio), verifies boot / --qa-smoke,
# upgrades in place preserving saves, uninstalls and verifies saves again, then
# launches the portable ZIP build from a fresh extraction. Logs every check and
# writes redo-state/coop/clean_install_result.json.
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\clean_install.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\clean_install.ps1 -OutputRoot dist\coop\mock-stage -BootOnly
#
# -BootOnly: when the game does not implement --qa-smoke yet, launch with
#   --quit-after 180 instead and record the run as boot-only (NOT a full
#   clean-install gate pass; qa_smoke_verified=false in the JSON/log).
#
# Isolation: the child process gets APPDATA/LOCALAPPDATA pointed at the work
#   folder, so Godot's user:// (saves, qa_smoke.json) lands in a fresh fake
#   profile and the real user's saves are never touched. NSIS runs with /TEST
#   so no shortcuts or registry keys are written. Nothing is deleted outside the
#   work folder. The real user profile/registry is snapshotted before/after.

[CmdletBinding()]
param(
    [string]$OutputRoot = 'dist',
    [string]$LogDir = 'redo-state/coop',
    [string]$Version = '',
    [string]$WorkRoot = '',
    [switch]$BootOnly,
    [string]$SmokeArg = '--qa-smoke',
    [int]$SmokeTimeoutSec = 60,
    [int]$InstallerTimeoutSec = 300,
    [switch]$PortableOnly,
    [string]$HiddenRun = ''
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$hiddenRunPath = if ($HiddenRun) { if ([IO.Path]::IsPathRooted($HiddenRun)) { [IO.Path]::GetFullPath($HiddenRun) } else { [IO.Path]::GetFullPath((Join-Path $root $HiddenRun)) } } else { Join-Path $root 'tools\hidden_run.ps1' }
if (-not (Test-Path -LiteralPath $hiddenRunPath)) {
    throw "Hidden-desktop launcher not found: $hiddenRunPath. GUI smoke runs must go through tools\hidden_run.ps1 (never launch a visible game window); pass -HiddenRun <path>."
}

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

$outputRootFull = Resolve-FullPath $OutputRoot
$logDirFull = Resolve-FullPath $LogDir
New-Item -ItemType Directory -Force -Path $logDirFull | Out-Null

$stamp = [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss')
$logLines = New-Object System.Collections.Generic.List[string]
$checks = New-Object System.Collections.Generic.List[object]
$failures = New-Object System.Collections.Generic.List[string]

function Write-Log([string]$Text) {
    $script:logLines.Add($Text)
    [Console]::Out.WriteLine($Text)
}

function Test-Check([string]$Name, [bool]$Condition, [string]$Detail = '') {
    $entry = [ordered]@{ name = $Name; pass = $Condition; detail = $Detail }
    $script:checks.Add($entry)
    if ($Condition) {
        Write-Log ("[PASS] " + $Name)
    } else {
        $msg = if ($Detail) { "$Name :: $Detail" } else { $Name }
        $script:failures.Add($msg)
        Write-Log ("[FAIL] " + $msg)
    }
    return $Condition
}

function Invoke-Captured([string]$FilePath, [string]$ArgumentString, [string]$StdOut, [string]$StdErr, [int]$TimeoutSec) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $proc = Start-Process -FilePath $FilePath -ArgumentList $ArgumentString -PassThru -WindowStyle Hidden -RedirectStandardOutput $StdOut -RedirectStandardError $StdErr
    $exited = $proc.WaitForExit($TimeoutSec * 1000)
    if (-not $exited) {
        & taskkill /PID $proc.Id /T /F 2>&1 | Out-Null
        try { [void]$proc.WaitForExit(5000) } catch { }
        $sw.Stop()
        return @{ exited = $false; code = -1; seconds = [Math]::Round($sw.Elapsed.TotalSeconds, 1); timed_out = $true }
    }
    $proc.Refresh()
    $sw.Stop()
    return @{ exited = $true; code = $proc.ExitCode; seconds = [Math]::Round($sw.Elapsed.TotalSeconds, 1); timed_out = $false }
}

function Invoke-Installer([string]$Installer, [string]$Arguments, [int]$TimeoutSec, [string]$Label) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $proc = Start-Process -FilePath $Installer -ArgumentList $Arguments -PassThru -WindowStyle Hidden
    $exited = $proc.WaitForExit($TimeoutSec * 1000)
    if (-not $exited) {
        & taskkill /PID $proc.Id /T /F 2>&1 | Out-Null
        $sw.Stop()
        return @{ exited = $false; code = -1; seconds = [Math]::Round($sw.Elapsed.TotalSeconds, 1) }
    }
    $proc.Refresh()
    $sw.Stop()
    return @{ exited = $true; code = $proc.ExitCode; seconds = [Math]::Round($sw.Elapsed.TotalSeconds, 1) }
}

function Read-Text([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    try { return [IO.File]::ReadAllText($Path) } catch { return '' }
}

function Find-GameLogErrors([string]$Text) {
    $bad = @()
    foreach ($line in ($Text -split "`r?`n")) {
        if ($line -match 'SCRIPT ERROR:|(^|\s)ERROR:') { $bad += $line.Trim() }
    }
    return $bad
}

# Splits engine diagnostics into real runtime errors (fail) and exit-teardown
# leak diagnostics (recorded as warnings). Godot prints
# `ERROR: N resources still in use at exit.` / `WARNING: N ObjectDB instances
# were leaked at exit` while tearing the engine down; these are quality
# warnings, not runtime failures, so they are surfaced in the log + JSON but do
# not fail the boot/QA-smoke check. Any other ERROR/SCRIPT ERROR line still fails.
function Split-GameLogDiagnostics([string]$Text) {
    $errors = @()
    $shutdown = @()
    foreach ($line in ($Text -split "`r?`n")) {
        $trimmed = $line.Trim()
        if ($trimmed -eq '') { continue }
        $isError = $trimmed -match 'SCRIPT ERROR:|(^|\s)ERROR:'
        $isLeak = $trimmed -match 'resources still in use at exit|ObjectDB instances were leaked at exit'
        if ($isLeak) {
            $shutdown += $trimmed
        } elseif ($isError) {
            $errors += $trimmed
        }
    }
    return @{ errors = $errors; shutdown = $shutdown }
}

# --- inputs ------------------------------------------------------------------
$version = $Version
if (-not $version) {
    $bi = Join-Path $outputRootFull 'BUILD_INFO.json'
    if (Test-Path -LiteralPath $bi) {
        try { $version = [string]((Get-Content -LiteralPath $bi -Raw | ConvertFrom-Json).version) } catch { $version = '' }
    }
}
if (-not $version) {
    $projectFile = Join-Path $root 'project.godot'
    if (Test-Path -LiteralPath $projectFile) {
        $pt = [IO.File]::ReadAllText($projectFile)
        if ($pt -match 'config/version="([^"]+)"') { $version = $Matches[1] }
    }
}
if (-not $version) { $version = '1.0.0' }

$projectName = 'Kitten Tower'
$projectFile = Join-Path $root 'project.godot'
if (Test-Path -LiteralPath $projectFile) {
    $pt = [IO.File]::ReadAllText($projectFile)
    if ($pt -match 'config/name="([^"]+)"') { $projectName = $Matches[1] }
}

$installer = Join-Path $outputRootFull ("KittenTower-{0}-Setup.exe" -f $version)
$portableZip = Join-Path $outputRootFull ("KittenTower-{0}-windows.zip" -f $version)
$packageWinDir = Join-Path $outputRootFull 'windows'
if (-not $WorkRoot) {
    $WorkRoot = Join-Path $outputRootFull ("clean-install\{0}" -f $stamp)
}
$workFull = Resolve-FullPath $WorkRoot
if (Test-Path -LiteralPath $workFull) {
    # Fresh fixture directory per run; only ever remove the directory under the
    # configured work root that this script is about to recreate.
    $resolvedOut = [IO.Path]::GetFullPath($outputRootFull).TrimEnd('\') + '\'
    if (-not ([IO.Path]::GetFullPath($workFull) + '\').StartsWith($resolvedOut, [StringComparison]::OrdinalIgnoreCase) -and -not $workFull.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()), [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to clear WorkRoot outside the output root/temp: $workFull"
    }
    Remove-Item -LiteralPath $workFull -Recurse -Force
}
$installDir = Join-Path $workFull 'install'
$appdataDir = Join-Path $workFull 'appdata'
$localappdataDir = Join-Path $workFull 'localappdata'
$portableDir = Join-Path $workFull 'portable'
$portableAppdata = Join-Path $workFull 'portable-appdata'
$portableLocalappdata = Join-Path $workFull 'portable-localappdata'
$userDataDir = Join-Path $appdataDir ("Godot\app_userdata\$projectName")
$portableUserDataDir = Join-Path $portableAppdata ("Godot\app_userdata\$projectName")
New-Item -ItemType Directory -Force -Path $installDir, $appdataDir, $localappdataDir, $portableDir, $portableAppdata, $portableLocalappdata | Out-Null

Write-Log ("CLEAN_INSTALL start version={0} output={1} work={2} mode={3}" -f $version, $outputRootFull, $workFull, $(if ($BootOnly) { 'boot_only' } else { 'qa_smoke' }))
Write-Log ("  project_name='{0}' user_data_dir='{1}'" -f $projectName, $userDataDir)
Write-Log ("  installer='{0}' portable_zip='{1}'" -f $installer, $portableZip)

# --- snapshot the real user profile / registry (must not change in TEST mode) -
$realUninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower'
$realAppKey = 'HKCU:\Software\KittenTower'
$realStartMenuDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Kitten Tower'
$realUserData = Join-Path $env:APPDATA ("Godot\app_userdata\$projectName")
$snapshotBefore = [ordered]@{
    uninstall_key = Test-Path -LiteralPath $realUninstallKey
    app_key = Test-Path -LiteralPath $realAppKey
    start_menu_dir = Test-Path -LiteralPath $realStartMenuDir
    real_user_data = Test-Path -LiteralPath $realUserData
}
Write-Log ("  real-profile snapshot before: uninstall_key={0} app_key={1} start_menu={2} real_user_data={3}" -f $snapshotBefore.uninstall_key, $snapshotBefore.app_key, $snapshotBefore.start_menu_dir, $snapshotBefore.real_user_data)

# --- sentinel save fixture (simulates an existing save that must survive) ----
$sentinelPath = Join-Path $userDataDir 'saves\sentinel-save.json'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $sentinelPath) | Out-Null
$sentinelBody = '{"sentinel":"kitten-tower-clean-install","purpose":"must survive upgrade and uninstall","version":1}'
Write-Utf8NoBom $sentinelPath ($sentinelBody + "`n")
$sentinelHash = Get-Sha256 $sentinelPath
$realProfilePath = Join-Path $userDataDir 'profile.json'
$realProfileHash = ''

$result = [ordered]@{
    stamp = $stamp
    mode = if ($BootOnly) { 'boot_only' } else { 'qa_smoke' }
    qa_smoke_verified = $false
    full_gate_verified = $false
    version = $version
    output_root = $outputRootFull
    work_root = $workFull
    log_path = ''
    checks_total = 0
    checks_passed = 0
    failures = @()
    installer = [ordered]@{ path = $installer; tested = $false; install_ok = $false; upgrade_ok = $false; uninstall_ok = $false }
    portable = [ordered]@{ path = $portableZip; tested = $false; launch_ok = $false }
    smoke = [ordered]@{ mode = ''; exit_code = -1; seconds = 0; qa_smoke_marker = $false; qa_smoke_json = ''; screens = @(); errors = @(); shutdown_diagnostics = @(); exit_leak_free = $true; hidden_desktop = $true }
    save_preservation = [ordered]@{
        sentinel_path = $sentinelPath
        sentinel_sha256 = $sentinelHash
        preserved_after_upgrade = $false
        preserved_after_uninstall = $false
        portable_preserved = $false
        real_save_path = (Join-Path $userDataDir 'profile.json')
        real_save_present_after_first_launch = $false
        real_save_sha256_after_first_launch = ''
        real_save_preserved_after_upgrade = $false
        real_save_preserved_after_uninstall = $false
    }
    real_profile_unchanged = $false
    finished_at_utc = ''
}

# --- helper: launch an exported game exe on the hidden desktop with isolated user data ---
# Uses tools/hidden_run.ps1 (dedicated hidden Windows desktop) so no game window
# can appear on the user's desktop. APPDATA/LOCALAPPDATA are overridden in the
# child environment so Godot's user:// lands in the fresh fake profile.
function Invoke-GameSmoke([string]$ExePath, [string]$Tag, [string]$AppData, [string]$LocalAppData, [string]$UserData, [string]$OutBase) {
    $stdout = "$OutBase-$Tag.stdout.log"
    $stderr = "$OutBase-$Tag.stderr.log"
    $qaJson = Join-Path $UserData 'qa_smoke.json'
    if (Test-Path -LiteralPath $qaJson) { Remove-Item -LiteralPath $qaJson -Force }
    $argsParts = @('--audio-driver', 'Dummy')
    if ($BootOnly) {
        $argsParts += @('--quit-after', '180')
    } else {
        $argsParts += @('--', $SmokeArg)
    }
    $argLine = $argsParts -join ' '
    $oldAppData = $env:APPDATA
    $oldLocalAppData = $env:LOCALAPPDATA
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $hiddenText = ''
    $hiddenExit = -1
    try {
        $env:APPDATA = $AppData
        $env:LOCALAPPDATA = $LocalAppData
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $hraw = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $hiddenRunPath -Exe $ExePath -GameArgLine $argLine -Log $stdout -ErrLog $stderr -WorkDir $root -TimeoutSec $SmokeTimeoutSec 2>&1
        $hiddenExit = $LASTEXITCODE
        $ErrorActionPreference = $prevEap
        $hiddenText = (($hraw | ForEach-Object { [string]$_ }) -join "`n")
    } finally {
        $env:APPDATA = $oldAppData
        $env:LOCALAPPDATA = $oldLocalAppData
    }
    $sw.Stop()
    $markerMatch = [regex]::Match($hiddenText, 'HIDDEN_RUN_EXIT=(-?\d+)')
    $exitCode = if ($markerMatch.Success) { [int]$markerMatch.Groups[1].Value } else { -999 }
    $timedOut = ($exitCode -eq -2000)
    $exited = (-not $timedOut) -and ($exitCode -ne -999) -and ($exitCode -ne -1000) -and ($exitCode -ne -1001)
    $run = @{
        exited = $exited
        code = $exitCode
        timed_out = $timedOut
        seconds = [Math]::Round($sw.Elapsed.TotalSeconds, 1)
        hidden_runner_exit = $hiddenExit
        hidden_runner_output = $hiddenText
    }
    $outText = (Read-Text $stdout) + "`n" + (Read-Text $stderr)
    $diag = Split-GameLogDiagnostics $outText
    $errors = @($diag.errors)
    $shutdownDiagnostics = @($diag.shutdown)
    $marker = $outText -match 'QA_SMOKE PASS'
    $screens = @()
    $qaText = ''
    $qaPassFlag = $true
    $qaErrors = @()
    if (Test-Path -LiteralPath $qaJson) {
        $qaText = Read-Text $qaJson
        try {
            $parsed = $qaText | ConvertFrom-Json
            if ($parsed.PSObject.Properties.Name -contains 'pass') { $qaPassFlag = [bool]$parsed.pass }
            if ($parsed.PSObject.Properties.Name -contains 'ok') { $qaPassFlag = [bool]$parsed.ok }
            if ($parsed.PSObject.Properties.Name -contains 'errors') {
                foreach ($e in $parsed.errors) { $qaErrors += [string]$e }
            }
            if ($parsed.PSObject.Properties.Name -contains 'screens') {
                foreach ($s in $parsed.screens) { $screens += [string]$s }
            }
            if ($parsed.PSObject.Properties.Name -contains 'visited') {
                foreach ($s in $parsed.visited) { $screens += [string]$s }
            }
        } catch {
            $qaPassFlag = $false
            $errors += "qa_smoke.json parse failed: $($_.Exception.Message)"
        }
    }
    $screensText = ($screens -join ',')
    $hasHome = ($screensText -match 'home') -or ($qaText -match '"home"')
    $hasPlay = ($screensText -match 'play') -or ($qaText -match '"play"') -or ($qaText -match '"gameplay"')
    $hasCatSelect = ($screensText -match 'cat.?select') -or ($qaText -match 'cat-select')
    return @{
        run = $run
        marker = $marker
        qa_json_exists = (Test-Path -LiteralPath $qaJson)
        qa_json = $qaJson
        qa_text = $qaText
        qa_pass_flag = $qaPassFlag
        screens = $screens
        has_home = $hasHome
        has_play = $hasPlay
        has_cat_select = $hasCatSelect
        qa_errors = $qaErrors
        errors = $errors
        shutdown = $shutdownDiagnostics
        stdout = $stdout
        stderr = $stderr
    }
}

function Test-GameLaunch([string]$Label, [string]$ExePath, [string]$AppData, [string]$LocalAppData, [string]$UserData, [string]$OutBase, [bool]$RequireQaSmoke) {
    $smoke = Invoke-GameSmoke $ExePath $Label $AppData $LocalAppData $UserData $OutBase
    $run = $smoke.run
    Write-Log ("  smoke[{0}] exit={1} timed_out={2} seconds={3} marker={4} qa_json={5} hidden_desktop=true" -f $Label, $run.code, $run.timed_out, $run.seconds, $smoke.marker, $smoke.qa_json_exists)
    if ($run.hidden_runner_output -and ($run.hidden_runner_output -notmatch 'HIDDEN_RUN_EXIT=')) {
        Write-Log ("  hidden_run output: " + $run.hidden_runner_output)
    }
    [void](Test-Check ("$Label`: process exits 0 (no timeout)") ($run.exited -and $run.code -eq 0) ("exit=$($run.code) timed_out=$($run.timed_out) seconds=$($run.seconds)"))
    $outText = (Read-Text $smoke.stdout) + "`n" + (Read-Text $smoke.stderr)
    [void](Test-Check ("$Label`: engine started (Godot banner logged)") ($outText -match 'Godot Engine'))
    [void](Test-Check ("$Label`: no runtime SCRIPT ERROR / ERROR lines in game log") ($smoke.errors.Count -eq 0) (($smoke.errors | Select-Object -First 3) -join ' | '))
    if ($smoke.shutdown.Count -gt 0) {
        Write-Log ("  smoke[{0}] exit-teardown diagnostics (recorded warning, not a runtime failure): {1}" -f $Label, (($smoke.shutdown | Select-Object -Unique | Select-Object -First 4) -join ' | '))
    }
    if ($RequireQaSmoke) {
        [void](Test-Check ("$Label`: QA_SMOKE PASS marker present") $smoke.marker)
        [void](Test-Check ("$Label`: user://qa_smoke.json written to isolated profile") $smoke.qa_json_exists ("expected $($smoke.qa_json)"))
        [void](Test-Check ("$Label`: qa_smoke.json reports pass") $smoke.qa_pass_flag)
        [void](Test-Check ("$Label`: qa_smoke visited Home") $smoke.has_home ("screens=$($smoke.screens -join ',')"))
        [void](Test-Check ("$Label`: qa_smoke visited cat select") $smoke.has_cat_select ("screens=$($smoke.screens -join ',')"))
        [void](Test-Check ("$Label`: qa_smoke visited Play/Gameplay") $smoke.has_play ("screens=$($smoke.screens -join ',')"))
        [void](Test-Check ("$Label`: qa_smoke.json reports no errors") ($smoke.qa_errors.Count -eq 0) (($smoke.qa_errors | Select-Object -First 4) -join ', '))
    } else {
        Write-Log ("  smoke[{0}] BOOT-ONLY: --qa-smoke not exercised (BootOnly mode)" -f $Label)
    }
    return $smoke
}

$installerTestsRan = $false
$portableTestsRan = $false

# ============================================================================
# A. Installer clean-install / upgrade / uninstall
# ============================================================================
if (-not $PortableOnly) {
    if (-not (Test-Path -LiteralPath $installer)) {
        [void](Test-Check 'installer exists' $false ("missing " + $installer))
    } elseif (-not (Test-Path -LiteralPath (Join-Path $packageWinDir 'KittenTower.exe'))) {
        [void](Test-Check 'staged windows package exists' $false ("missing " + (Join-Path $packageWinDir 'KittenTower.exe')))
    } else {
        $installerTestsRan = $true
        $result.installer.tested = $true
        $installArgs = "/S /TEST /D=$installDir"
        Write-Log ("  install: '{0}' {1}" -f $installer, $installArgs)
        $inst = Invoke-Installer $installer $installArgs $InstallerTimeoutSec 'install'
        Write-Log ("  install exit={0} exited={1} seconds={2}" -f $inst.code, $inst.exited, $inst.seconds)
        [void](Test-Check 'install: silent /TEST install exits 0' ($inst.exited -and $inst.code -eq 0) ("exit=$($inst.code)"))

        $expectedFiles = @('KittenTower.exe', 'KittenTower.pck', 'Uninstall.exe', 'BUILD_INFO.json')
        foreach ($f in $expectedFiles) {
            [void](Test-Check ("install: {0} present in fresh install directory" -f $f) (Test-Path -LiteralPath (Join-Path $installDir $f)))
        }
        $installedExe = Join-Path $installDir 'KittenTower.exe'
        $installedPck = Join-Path $installDir 'KittenTower.pck'
        if ((Test-Path -LiteralPath $installedExe) -and (Test-Path -LiteralPath $installedPck)) {
            [void](Test-Check 'install: installed exe matches staged release exe (sha256)' ((Get-Sha256 $installedExe) -eq (Get-Sha256 (Join-Path $packageWinDir 'KittenTower.exe'))))
            [void](Test-Check 'install: installed pck matches staged release pck (sha256)' ((Get-Sha256 $installedPck) -eq (Get-Sha256 (Join-Path $packageWinDir 'KittenTower.pck'))))
        }
        [void](Test-Check 'install: TEST mode wrote no uninstall registry key' ((Test-Path -LiteralPath $realUninstallKey) -eq $snapshotBefore.uninstall_key))
        [void](Test-Check 'install: TEST mode wrote no app registry key' ((Test-Path -LiteralPath $realAppKey) -eq $snapshotBefore.app_key))
        [void](Test-Check 'install: TEST mode created no Start Menu folder' ((Test-Path -LiteralPath $realStartMenuDir) -eq $snapshotBefore.start_menu_dir))
        $result.installer.install_ok = ($inst.exited -and $inst.code -eq 0)

        if (Test-Path -LiteralPath $installedExe) {
            $smoke = Test-GameLaunch 'installed' $installedExe $appdataDir $localappdataDir $userDataDir (Join-Path $workFull 'smoke') (-not $BootOnly)
            $result.smoke.mode = if ($BootOnly) { 'boot_only' } else { 'qa_smoke' }
            $result.smoke.exit_code = $smoke.run.code
            $result.smoke.seconds = $smoke.run.seconds
            $result.smoke.qa_smoke_marker = $smoke.marker
            $result.smoke.qa_smoke_json = $smoke.qa_json
            $result.smoke.screens = $smoke.screens
            $result.smoke.errors = $smoke.errors
            $result.smoke.shutdown_diagnostics = @($smoke.shutdown | Select-Object -Unique)
            $result.smoke.exit_leak_free = ($smoke.shutdown.Count -eq 0)
            if (-not $BootOnly -and $smoke.run.exited -and $smoke.run.code -eq 0 -and $smoke.marker -and $smoke.qa_json_exists -and $smoke.qa_pass_flag -and $smoke.has_home -and $smoke.has_cat_select -and $smoke.has_play -and $smoke.qa_errors.Count -eq 0) {
                $result.qa_smoke_verified = $true
            }
            [void](Test-Check 'smoke: isolated user data dir received game files (profile isolation)' (Test-Path -LiteralPath $userDataDir))
            [void](Test-Check 'smoke: sentinel save still present after first launch' ((Test-Path -LiteralPath $sentinelPath) -and ((Get-Sha256 $sentinelPath) -eq $sentinelHash)))
            $profileAfterFirst = Join-Path $userDataDir 'profile.json'
            $userDataListing = @()
            if (Test-Path -LiteralPath $userDataDir) {
                $userDataListing = @(Get-ChildItem -LiteralPath $userDataDir -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($userDataDir.Length + 1) })
            }
            Write-Log ("  isolated user data after first launch: " + ($userDataListing -join ', '))
            if (Test-Path -LiteralPath $profileAfterFirst) {
                $realProfilePath = $profileAfterFirst
                $realProfileHash = Get-Sha256 $profileAfterFirst
                $result.save_preservation.real_save_present_after_first_launch = $true
                $result.save_preservation.real_save_sha256_after_first_launch = $realProfileHash
                Write-Log ("  real save fixture: user://profile.json bytes={0} sha256={1}" -f (Get-Item -LiteralPath $profileAfterFirst).Length, $realProfileHash)
            } else {
                Write-Log '  NOTE: user://profile.json not present after --qa-smoke (app may isolate QA saves); sentinel-file preservation is still verified across upgrade/uninstall.'
            }
        }

        # --- upgrade in place ---
        Write-Log '  upgrade: re-running installer over the same directory'
        $upg = Invoke-Installer $installer $installArgs $InstallerTimeoutSec 'upgrade'
        Write-Log ("  upgrade exit={0} exited={1} seconds={2}" -f $upg.code, $upg.exited, $upg.seconds)
        [void](Test-Check 'upgrade: in-place reinstall exits 0' ($upg.exited -and $upg.code -eq 0) ("exit=$($upg.code)"))
        if ((Test-Path -LiteralPath $installedExe) -and (Test-Path -LiteralPath $installedPck)) {
            [void](Test-Check 'upgrade: exe hash still matches release' ((Get-Sha256 $installedExe) -eq (Get-Sha256 (Join-Path $packageWinDir 'KittenTower.exe'))))
            [void](Test-Check 'upgrade: pck hash still matches release' ((Get-Sha256 $installedPck) -eq (Get-Sha256 (Join-Path $packageWinDir 'KittenTower.pck'))))
        }
        $keepUpgrade = (Test-Path -LiteralPath $sentinelPath) -and ((Get-Sha256 $sentinelPath) -eq $sentinelHash)
        $result.save_preservation.preserved_after_upgrade = $keepUpgrade
        [void](Test-Check 'upgrade: sentinel save preserved byte-for-byte' $keepUpgrade)
        $keepRealSaveUpgrade = $true
        if ($realProfileHash) {
            $keepRealSaveUpgrade = (Test-Path -LiteralPath $realProfilePath) -and ((Get-Sha256 $realProfilePath) -eq $realProfileHash)
            $result.save_preservation.real_save_preserved_after_upgrade = $keepRealSaveUpgrade
            [void](Test-Check 'upgrade: real user://profile.json save preserved byte-for-byte' $keepRealSaveUpgrade)
        }
        $result.installer.upgrade_ok = ($upg.exited -and $upg.code -eq 0 -and $keepUpgrade -and $keepRealSaveUpgrade)

        # --- uninstall ---
        $uninstaller = Join-Path $installDir 'Uninstall.exe'
        if (-not (Test-Path -LiteralPath $uninstaller)) {
            [void](Test-Check 'uninstall: Uninstall.exe present' $false)
        } else {
            $installDirUserFile = Join-Path $installDir 'user-kept-file.txt'
            Write-Utf8NoBom $installDirUserFile ("unrelated user file must survive uninstall`n")
            $installDirUserHash = Get-Sha256 $installDirUserFile
            $uninstallArgs = "/S /TEST"
            Write-Log ("  uninstall: '{0}' {1}" -f $uninstaller, $uninstallArgs)
            $un = Invoke-Installer $uninstaller $uninstallArgs $InstallerTimeoutSec 'uninstall'
            Write-Log ("  uninstall exit={0} exited={1} seconds={2}" -f $un.code, $un.exited, $un.seconds)
            [void](Test-Check 'uninstall: silent /TEST uninstall exits 0' ($un.exited -and $un.code -eq 0) ("exit=$($un.code)"))
            # NSIS uninstallers relaunch a copy from %TEMP% and the launcher exits
            # before the copy finishes deleting files; wait for removal to settle.
            $ownedNames = @('KittenTower.exe', 'KittenTower.pck', 'BUILD_INFO.json', 'Uninstall.exe', 'RELEASE_NOTES.md', 'THIRD_PARTY_NOTICES.txt')
            $settleSw = [System.Diagnostics.Stopwatch]::StartNew()
            do {
                $pending = @()
                foreach ($f in $ownedNames) {
                    if (Test-Path -LiteralPath (Join-Path $installDir $f)) { $pending += $f }
                }
                if ($pending.Count -eq 0) { break }
                Start-Sleep -Milliseconds 250
            } while ($settleSw.Elapsed.TotalSeconds -lt 20)
            $settleSw.Stop()
            Write-Log ("  uninstall settle: waited_s={0} remaining={1}" -f [Math]::Round($settleSw.Elapsed.TotalSeconds, 1), ($pending -join ', '))
            $leftover = @()
            foreach ($f in $ownedNames) {
                if (Test-Path -LiteralPath (Join-Path $installDir $f)) { $leftover += $f }
            }
            $result.installer['uninstall_settle_s'] = [Math]::Round($settleSw.Elapsed.TotalSeconds, 1)
            [void](Test-Check 'uninstall: all installer-owned application files removed' ($leftover.Count -eq 0) ("leftover=" + ($leftover -join ', ')))
            [void](Test-Check 'uninstall: unrelated file in install dir preserved' ((Test-Path -LiteralPath $installDirUserFile) -and ((Get-Sha256 $installDirUserFile) -eq $installDirUserHash)))
            $keepUninstall = (Test-Path -LiteralPath $sentinelPath) -and ((Get-Sha256 $sentinelPath) -eq $sentinelHash)
            $result.save_preservation.preserved_after_uninstall = $keepUninstall
            [void](Test-Check 'uninstall: sentinel save preserved byte-for-byte in user profile' $keepUninstall)
            $keepRealSaveUninstall = $true
            if ($realProfileHash) {
                $keepRealSaveUninstall = (Test-Path -LiteralPath $realProfilePath) -and ((Get-Sha256 $realProfilePath) -eq $realProfileHash)
                $result.save_preservation.real_save_preserved_after_uninstall = $keepRealSaveUninstall
                [void](Test-Check 'uninstall: real user://profile.json save preserved byte-for-byte in user profile' $keepRealSaveUninstall)
            }
            [void](Test-Check 'uninstall: TEST mode left registry keys untouched' (((Test-Path -LiteralPath $realUninstallKey) -eq $snapshotBefore.uninstall_key) -and ((Test-Path -LiteralPath $realAppKey) -eq $snapshotBefore.app_key)))
            [void](Test-Check 'uninstall: TEST mode left Start Menu untouched' ((Test-Path -LiteralPath $realStartMenuDir) -eq $snapshotBefore.start_menu_dir))
            $result.installer.uninstall_ok = ($un.exited -and $un.code -eq 0 -and $leftover.Count -eq 0 -and $keepUninstall -and $keepRealSaveUninstall)
        }
    }
}

# ============================================================================
# B. Portable ZIP clean extraction + launch
# ============================================================================
if (Test-Path -LiteralPath $portableZip) {
    $portableTestsRan = $true
    $result.portable.tested = $true
    try {
        Expand-Archive -LiteralPath $portableZip -DestinationPath $portableDir -Force
        [void](Test-Check 'portable: ZIP extracts without error' $true)
    } catch {
        [void](Test-Check 'portable: ZIP extracts without error' $false ($_.Exception.Message))
    }
    $portableExe = Join-Path $portableDir 'KittenTower.exe'
    $portablePck = Join-Path $portableDir 'KittenTower.pck'
    [void](Test-Check 'portable: extracted exe + pck present' ((Test-Path -LiteralPath $portableExe) -and (Test-Path -LiteralPath $portablePck)))
    if (Test-Path -LiteralPath $portableExe) {
        [void](Test-Check 'portable: extracted exe matches staged release exe' ((Get-Sha256 $portableExe) -eq (Get-Sha256 (Join-Path $packageWinDir 'KittenTower.exe'))))
        $portableSentinel = Join-Path $portableUserDataDir 'saves\sentinel-save.json'
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $portableSentinel) | Out-Null
        Write-Utf8NoBom $portableSentinel ($sentinelBody + "`n")
        $portableSentinelHash = Get-Sha256 $portableSentinel
        $smoke = Test-GameLaunch 'portable' $portableExe $portableAppdata $portableLocalappdata $portableUserDataDir (Join-Path $workFull 'smoke') (-not $BootOnly)
        $result.portable.launch_ok = ($smoke.run.exited -and $smoke.run.code -eq 0 -and $smoke.errors.Count -eq 0)
        $keepPortable = (Test-Path -LiteralPath $portableSentinel) -and ((Get-Sha256 $portableSentinel) -eq $portableSentinelHash)
        $result.save_preservation.portable_preserved = $keepPortable
        [void](Test-Check 'portable: sentinel save preserved and isolated in portable profile' $keepPortable)
        if ($result.portable.launch_ok -and -not $BootOnly -and $smoke.marker -and $smoke.qa_json_exists -and $smoke.has_home -and $smoke.has_cat_select -and $smoke.has_play -and $smoke.qa_errors.Count -eq 0) {
            $result.qa_smoke_verified = $true
        }
        if ($smoke.marker) { $result.smoke.qa_smoke_marker = $true }
    }
} else {
    [void](Test-Check 'portable ZIP exists' $false ("missing " + $portableZip))
}

# --- real profile snapshot after ---------------------------------------------
$snapshotAfter = [ordered]@{
    uninstall_key = Test-Path -LiteralPath $realUninstallKey
    app_key = Test-Path -LiteralPath $realAppKey
    start_menu_dir = Test-Path -LiteralPath $realStartMenuDir
    real_user_data = Test-Path -LiteralPath $realUserData
}
$profileUnchanged = ($snapshotBefore.uninstall_key -eq $snapshotAfter.uninstall_key) -and ($snapshotBefore.app_key -eq $snapshotAfter.app_key) -and ($snapshotBefore.start_menu_dir -eq $snapshotAfter.start_menu_dir)
$result.real_profile_unchanged = $profileUnchanged
[void](Test-Check 'isolation: real user registry / Start Menu unchanged by TEST runs' $profileUnchanged ("before=$($snapshotBefore | ConvertTo-Json -Compress) after=$($snapshotAfter | ConvertTo-Json -Compress)"))
Write-Log ("  real-profile snapshot after: uninstall_key={0} app_key={1} start_menu={2} real_user_data={3}" -f $snapshotAfter.uninstall_key, $snapshotAfter.app_key, $snapshotAfter.start_menu_dir, $snapshotAfter.real_user_data)

# --- finalize ----------------------------------------------------------------
$result.checks_total = $checks.Count
$result.checks_passed = @($checks | Where-Object { $_.pass }).Count
$result.failures = @($failures)
$result.finished_at_utc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
$passed = ($failures.Count -eq 0) -and ($checks.Count -gt 0)
if (-not $BootOnly) {
    $result.full_gate_verified = ($passed -and $result.qa_smoke_verified -and $result.installer.tested -and $result.portable.tested)
} else {
    $result.qa_smoke_verified = $false
    $result.full_gate_verified = $false
}

$logPath = Join-Path $logDirFull 'clean_install.log'
$jsonPath = Join-Path $logDirFull 'clean_install_result.json'
$result.log_path = $logPath
if (-not $BootOnly) {
    if ($passed -and $result.qa_smoke_verified) {
        Write-Log ("CLEAN_INSTALL PASS checks={0}/{1} qa_smoke_verified=true installer_tested={2} portable_tested={3}" -f $result.checks_passed, $result.checks_total, $result.installer.tested, $result.portable.tested)
    } else {
        Write-Log ("CLEAN_INSTALL FAIL checks={0}/{1} failures={2} qa_smoke_verified={3}" -f $result.checks_passed, $result.checks_total, $failures.Count, $result.qa_smoke_verified)
    }
} else {
    Write-Log ("CLEAN_INSTALL BOOT_ONLY {0} checks={1}/{2} failures={3} (QA smoke NOT verified; not a clean-install gate pass)" -f $(if ($passed) { 'PASS' } else { 'FAIL' }), $result.checks_passed, $result.checks_total, $failures.Count)
}
foreach ($f in $failures) { Write-Log ("  FAILED: " + $f) }
Write-Log ("  work_root=" + $workFull)
Write-Log ("  result_json=" + $jsonPath)
Write-Log ("  log=" + $logPath)
Write-Utf8NoBom $logPath (($logLines -join "`n") + "`n")
Write-Utf8NoBom $jsonPath (($result | ConvertTo-Json -Depth 10) + "`n")
if ($passed -and (-not $BootOnly) -and $result.qa_smoke_verified) { exit 0 }
if ($passed -and $BootOnly) { exit 0 }
exit 1
