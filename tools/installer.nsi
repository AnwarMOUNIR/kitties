; Kitten Tower - per-user Windows installer (NSIS 3.13, Unicode, EN + FR).
;
; Compiled by tools/package_release.ps1 using the NSIS 3.13 cached under
; _legacy/pre-redo-*/tools/cache/nsis/nsis-3.13 (build tooling only, never
; shipped). Defines passed on the makensis command line:
;   VERSION=<x.y.z>        product version (also written to the uninstall key)
;   SRC_DIR=<abs dir>      staged client folder (KittenTower.exe/.pck/BUILD_INFO.json)
;   OUT_FILE=<abs path>    installer output path
;   INCLUDE_NOTICES        include RELEASE_NOTES.md / THIRD_PARTY_NOTICES.txt
;   ICON_FILE=<abs .ico>   optional installer icon
;
; Properties:
;   * per-user install only (RequestExecutionLevel user, $LOCALAPPDATA\Programs\KittenTower)
;   * English + French MUI pages, user picks the language at start
;   * /S silent mode (defaults to English) for automated clean-install tests
;   * /TEST fixture mode: installs/removes only the listed app files in the
;     chosen /D= directory; never writes shortcuts, registry keys or touches
;     user data (saves live under %APPDATA%\Godot\app_userdata and are never
;     removed by this installer or its uninstaller)
;   * /D=<dir> overrides the install directory (NSIS standard, must be last)
;   * uninstaller removes only the listed app files; RMDir leaves unrelated
;     user files in the install folder untouched

Unicode True
!include "MUI2.nsh"
!include "FileFunc.nsh"
!include "LogicLib.nsh"

!ifndef VERSION
  !define VERSION "1.0.0"
!endif
!ifndef SRC_DIR
  !define SRC_DIR "..\dist\windows"
!endif
!ifndef OUT_FILE
  !define OUT_FILE "..\dist\KittenTower-Setup.exe"
!endif

Name "Kitten Tower"
Caption "Kitten Tower ${VERSION} Setup"
BrandingText "Kitten Tower ${VERSION}"
OutFile "${OUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\KittenTower"
InstallDirRegKey HKCU "Software\KittenTower" "InstallDir"
RequestExecutionLevel user
SetCompressor zlib

!ifdef ICON_FILE
  Icon "${ICON_FILE}"
  UninstallIcon "${ICON_FILE}"
!endif

VIProductVersion "${VERSION}.0"
VIAddVersionKey /LANG=1033 "ProductName" "Kitten Tower"
VIAddVersionKey /LANG=1033 "FileDescription" "Kitten Tower Setup"
VIAddVersionKey /LANG=1033 "FileVersion" "${VERSION}.0"
VIAddVersionKey /LANG=1033 "ProductVersion" "${VERSION}.0"
VIAddVersionKey /LANG=1033 "CompanyName" "Kitten Tower"
VIAddVersionKey /LANG=1036 "ProductName" "Kitten Tower"
VIAddVersionKey /LANG=1036 "FileDescription" "Installation de Kitten Tower"
VIAddVersionKey /LANG=1036 "FileVersion" "${VERSION}.0"
VIAddVersionKey /LANG=1036 "ProductVersion" "${VERSION}.0"
VIAddVersionKey /LANG=1036 "CompanyName" "Kitten Tower"

Var TestMode

!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "French"

Function .onInit
  SetShellVarContext current
  StrCpy $TestMode "0"
  ${GetParameters} $0
  ClearErrors
  ${GetOptions} $0 "/TEST" $1
  IfErrors +2
  StrCpy $TestMode "1"
  ; English/French choice for interactive installs (skipped automatically in /S silent mode).
  !insertmacro MUI_LANGDLL_DISPLAY
FunctionEnd

Section "Kitten Tower" SecMain
  SectionIn RO
  SetShellVarContext current
  SetOutPath "$INSTDIR"
  SetOverwrite on
  File "${SRC_DIR}\KittenTower.exe"
  File "${SRC_DIR}\KittenTower.pck"
  File "${SRC_DIR}\BUILD_INFO.json"
!ifdef INCLUDE_NOTICES
  File "${SRC_DIR}\RELEASE_NOTES.md"
  File "${SRC_DIR}\THIRD_PARTY_NOTICES.txt"
!endif
  WriteUninstaller "$INSTDIR\Uninstall.exe"

  StrCmp $TestMode "1" test_mode_skip_links
  CreateDirectory "$SMPROGRAMS\Kitten Tower"
  CreateShortCut "$SMPROGRAMS\Kitten Tower\Kitten Tower.lnk" "$INSTDIR\KittenTower.exe"
  CreateShortCut "$SMPROGRAMS\Kitten Tower\Uninstall Kitten Tower.lnk" "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "Software\KittenTower" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower" "DisplayName" "Kitten Tower"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower" "Publisher" "Kitten Tower"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower" "DisplayIcon" "$INSTDIR\KittenTower.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower" "UninstallString" '$\"$INSTDIR\Uninstall.exe$\"'
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower" "QuietUninstallString" '$\"$INSTDIR\Uninstall.exe$\" /S'
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower" "NoRepair" 1
  test_mode_skip_links:
SectionEnd

Function un.onInit
  SetShellVarContext current
  StrCpy $TestMode "0"
  ${GetParameters} $0
  ClearErrors
  ${GetOptions} $0 "/TEST" $1
  IfErrors +2
  StrCpy $TestMode "1"
FunctionEnd

Section "Uninstall"
  SetShellVarContext current
  ; Remove only the files this installer owns. User saves live outside the
  ; install folder (%APPDATA%\Godot\app_userdata) and are deliberately kept.
  Delete "$INSTDIR\KittenTower.exe"
  Delete "$INSTDIR\KittenTower.pck"
  Delete "$INSTDIR\BUILD_INFO.json"
  Delete "$INSTDIR\RELEASE_NOTES.md"
  Delete "$INSTDIR\THIRD_PARTY_NOTICES.txt"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"

  StrCmp $TestMode "1" test_mode_skip_cleanup
  Delete "$SMPROGRAMS\Kitten Tower\Kitten Tower.lnk"
  Delete "$SMPROGRAMS\Kitten Tower\Uninstall Kitten Tower.lnk"
  RMDir "$SMPROGRAMS\Kitten Tower"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\KittenTower"
  DeleteRegKey HKCU "Software\KittenTower"
  test_mode_skip_cleanup:
SectionEnd
