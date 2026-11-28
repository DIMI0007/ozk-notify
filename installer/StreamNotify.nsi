; Build with NSIS 3:
; makensis /DPACKAGE_DIR=C:\path\to\package\stream-notify installer\StreamNotify.nsi
Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "nsDialogs.nsh"
!include "x64.nsh"

!ifndef PACKAGE_DIR
!error "Pass /DPACKAGE_DIR=path_to_staged_stream-notify_folder"
!endif
!ifndef INSTALL_SCRIPT
!error "Pass /DINSTALL_SCRIPT=absolute_path_to_Install-Notify.ps1"
!endif

Name "OZK Notify 1.0.25"
OutFile "OZKNotify-1.0.25-OBS33-Windows-x64-Setup.exe"
InstallDir "$PROGRAMFILES64\obs-studio"
RequestExecutionLevel admin
ShowInstDetails show
!define MUI_ABORTWARNING
!define MUI_DIRECTORYPAGE_TEXT_TOP "Укажите папку OBS Studio с bin\64bit\obs64.exe. Для Steam и Portable выберите их собственную папку OBS."
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
Page custom ModePage ModeLeave
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_LANGUAGE "Russian"
!insertmacro MUI_LANGUAGE "English"

Var InstallMode
Var StandardRadio
Var PortableRadio
Var PowerShell
Var ReportPath

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_ICONSTOP "Для OZK Notify нужна Windows x64."
    Abort
  ${EndIf}
  StrCpy $InstallMode "Standard"
FunctionEnd

Function ModePage
  nsDialogs::Create 1018
  Pop $0
  ${If} $0 == error
    Abort
  ${EndIf}
  ${NSD_CreateLabel} 0 0 100% 30u "Как запущена выбранная OBS?"
  Pop $0
  ${NSD_CreateRadioButton} 0 38u 100% 22u "Обычная или Steam OBS (папка ProgramData)"
  Pop $StandardRadio
  ${NSD_CreateRadioButton} 0 64u 100% 22u "Portable OBS (папка plugins внутри OBS)"
  Pop $PortableRadio
  ${NSD_Check} $StandardRadio
  nsDialogs::Show
FunctionEnd

Function ModeLeave
  ${NSD_GetState} $PortableRadio $0
  ${If} $0 == ${BST_CHECKED}
    StrCpy $InstallMode "Portable"
  ${Else}
    StrCpy $InstallMode "Standard"
  ${EndIf}
FunctionEnd

Section "OZK Notify" SecPlugin
  InitPluginsDir
  SetOutPath "$PLUGINSDIR\payload"
  File /r "${PACKAGE_DIR}\*"
  SetOutPath "$PLUGINSDIR"
  File /oname=Install-Notify.ps1 "${INSTALL_SCRIPT}"
  StrCpy $ReportPath "$TEMP\OZKNotify-install-report.txt"
  StrCpy $PowerShell "$WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
  IfFileExists "$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe" 0 +2
    StrCpy $PowerShell "$WINDIR\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
  DetailPrint "Проверка OBS 33, Windows x64, Qt и файлов плагина..."
  ExecWait '"$PowerShell" -NoProfile -ExecutionPolicy Bypass -File "$PLUGINSDIR\Install-Notify.ps1" -ObsRoot "$INSTDIR" -PayloadDir "$PLUGINSDIR\payload" -Mode "$InstallMode" -ReportPath "$ReportPath"' $0
  ${If} $0 != 0
    MessageBox MB_ICONSTOP "OZK Notify не установлен. Причина в отчёте: $ReportPath"
    Abort
  ${EndIf}
  DetailPrint "Файлы OZK Notify проверены после установки."
  MessageBox MB_ICONINFORMATION "OZK Notify установлен. Запустите OBS и откройте Док-панели > OZK Notify. Отчёт: $ReportPath"
SectionEnd
