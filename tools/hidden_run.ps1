param(
  [Parameter(Mandatory=$true)][string]$Exe,
  [string]$GameArgLine = "",
  [string]$Log = "redo-state/hidden_run.log",
  [string]$ErrLog = "redo-state/hidden_run.err",
  [string]$WorkDir = "C:\Users\Anwar\Documents\kitties",
  [int]$TimeoutSec = 120
)
# Runs a GUI renderer on a dedicated hidden Windows desktop so no window can appear
# on the user's desktop, steal focus, or show in Alt-Tab. Output is redirected by a
# temporary batch wrapper because the process is created on a non-interactive desktop.
$ErrorActionPreference = 'Stop'
$root = $WorkDir
$logPath = if ([System.IO.Path]::IsPathRooted($Log)) { $Log } else { Join-Path $root $Log }
$errPath = if ([System.IO.Path]::IsPathRooted($ErrLog)) { $ErrLog } else { Join-Path $root $ErrLog }
$logDir = Split-Path -Parent $logPath
if ($logDir) { New-Item -ItemType Directory -Force -Path $logDir | Out-Null }
Remove-Item -LiteralPath $logPath,$errPath -ErrorAction SilentlyContinue
$bat = Join-Path $env:TEMP ("dsh_hidden_{0}.cmd" -f ([guid]::NewGuid().ToString('N').Substring(0,8)))
$argLine = $GameArgLine
$lines = @(
  '@echo off',
  ('cd /d "' + $root + '"'),
  ('"' + $Exe + '" ' + $argLine + ' > "' + $logPath + '" 2> "' + $errPath + '"'),
  'exit /b %ERRORLEVEL%'
)
[System.IO.File]::WriteAllText($bat, ($lines -join "`r`n"), [System.Text.Encoding]::ASCII)
$cs = @'
using System;
using System.Runtime.InteropServices;
public static class HiddenDesktopRunner {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
  struct STARTUPINFO {
    public int cb; public string lpReserved; public string lpDesktop; public string lpTitle;
    public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
    public short wShowWindow, cbReserved2; public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
  }
  [StructLayout(LayoutKind.Sequential)]
  struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public int dwProcessId, dwThreadId; }
  [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  static extern IntPtr CreateDesktop(string name, IntPtr dev, IntPtr devmode, int flags, uint access, IntPtr sa);
  [DllImport("user32.dll", SetLastError=true)]
  static extern bool CloseDesktop(IntPtr h);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  static extern bool CreateProcess(string app, string cmd, IntPtr pa, IntPtr ta, bool inherit, uint flags, IntPtr env, string cwd, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
  [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
  [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr h, out uint code);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  public static int Run(string cmdLine, string cwd, int timeoutMs) {
    string deskName = "DSH_Hidden_" + System.Diagnostics.Process.GetCurrentProcess().Id + "_" + Guid.NewGuid().ToString("N").Substring(0, 6);
    IntPtr desk = CreateDesktop(deskName, IntPtr.Zero, IntPtr.Zero, 0, 0x000F01FF, IntPtr.Zero);
    if (desk == IntPtr.Zero) return -1000;
    var si = new STARTUPINFO();
    si.cb = Marshal.SizeOf(typeof(STARTUPINFO));
    si.lpDesktop = deskName;
    si.dwFlags = 1;
    si.wShowWindow = 0;
    PROCESS_INFORMATION pi;
    bool ok = CreateProcess(null, cmdLine, IntPtr.Zero, IntPtr.Zero, false, 0x08000000, IntPtr.Zero, cwd, ref si, out pi);
    if (!ok) { CloseDesktop(desk); return -1001; }
    uint w = WaitForSingleObject(pi.hProcess, (uint)timeoutMs);
    int result;
    if (w != 0) {
      try { System.Diagnostics.Process.GetProcessById(pi.dwProcessId).Kill(); } catch {}
      result = -2000;
    } else {
      uint code = 999;
      GetExitCodeProcess(pi.hProcess, out code);
      result = (int)code;
    }
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess); CloseDesktop(desk);
    return result;
  }
}
'@
if (-not ('HiddenDesktopRunner' -as [type])) { Add-Type -TypeDefinition $cs -Language CSharp }
$cmdLine = 'cmd.exe /d /c "' + $bat + '"'
$code = [HiddenDesktopRunner]::Run($cmdLine, $root, $TimeoutSec * 1000)
Remove-Item -LiteralPath $bat -ErrorAction SilentlyContinue
Write-Output "HIDDEN_RUN_EXIT=$code"
exit $(if ($code -eq 0) { 0 } else { 1 })
