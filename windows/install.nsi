Unicode True
!include "MUI2.nsh"
!include "nsDialogs.nsh"
!include "x64.nsh"
!include "WinVer.nsh"
!include "FileFunc.nsh"
Name "HaptiDeck"
!ifdef WITH_PRI
OutFile "..\.build\HaptiDeck-Windows-x64-PRI.exe"
!else
OutFile "..\.build\HaptiDeck-Windows-x64.exe"
!endif
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\HaptiDeck"
Icon "app.ico"
UninstallIcon "app.ico"
SetCompressor /FINAL zlib
VIProductVersion "1.0.0.49"
VIAddVersionKey "ProductName" "HaptiDeck"
VIAddVersionKey "FileDescription" "HaptiDeck Windows x64 Setup"
VIAddVersionKey "FileVersion" "1.0.0.49"
VIAddVersionKey "LegalCopyright" "HaptiDeck contributors"
!define REGKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\HaptiDeck"
!define WVKEY "SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"
!define MUI_ICON "app.ico"
!define MUI_UNICON "app.ico"
!define MUI_WELCOMEPAGE_TITLE "HaptiDeck · Windows x64"
!define MUI_WELCOMEPAGE_TEXT "$(Intro)"
!insertmacro MUI_PAGE_WELCOME
!ifdef WITH_PRI
Page custom PriPage PriLeave
!endif
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\HaptiDeck.exe"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"
!ifdef WITH_PRI
!include "pri\Wizard.nsh"
LangString Intro ${LANG_SIMPCHINESE} "安装到当前用户，创建桌面和开始菜单快捷方式。缺少 Microsoft Edge WebView2 运行时才会从本包安装。$\r$\n$\r$\n本包可离线安装。系统混音需单独勾选并授权。启用会降低 Windows 音频保护，并替换默认播放设备的音效。"
LangString Intro ${LANG_ENGLISH} "Installs for the current user with desktop and Start menu shortcuts. Includes the offline Microsoft Edge WebView2 Runtime installer for PCs that need it.$\r$\n$\r$\nSystem mix is optional and requires your approval. Enabling it reduces Windows audio protection and replaces device effects."
!else
LangString Intro ${LANG_SIMPCHINESE} "将为当前用户安装 HaptiDeck，并在桌面和开始菜单创建快捷方式。需要时将同时安装 Microsoft Edge WebView2 运行时。"
LangString Intro ${LANG_ENGLISH} "Install HaptiDeck for this user with desktop and Start menu shortcuts. Setup includes Microsoft Edge WebView2 Runtime for computers that need it."
LangString OldPRI ${LANG_SIMPCHINESE} "请先从 Windows 设置中卸载带有 PRI 的旧版 HaptiDeck，再重新安装。"
LangString OldPRI ${LANG_ENGLISH} "Uninstall the previous version of HaptiDeck with PRI from Windows Settings before installing."
!endif
LangString Busy ${LANG_SIMPCHINESE} "请先右键托盘图标退出 HaptiDeck，再点重试。"
LangString Busy ${LANG_ENGLISH} "Quit HaptiDeck from its tray menu, then retry."
LangString ErrorWV ${LANG_SIMPCHINESE} "WebView2 运行时安装失败。请检查设备策略或系统更新后重试。"
LangString ErrorWV ${LANG_ENGLISH} "WebView2 Runtime installation failed. Check device policies or system updates and try again."
Function .onInit
!ifdef WITH_PRI
  StrCpy $PriEnabled ${BST_UNCHECKED}
  StrCpy $PriChoiceState ${BST_UNCHECKED}
!endif
  ${IfNot} ${RunningX64}
  ${OrIfNot} ${AtLeastWin10}
    MessageBox MB_OK|MB_ICONSTOP "Windows 10/11 x64 required." /SD IDOK
    Abort
  ${EndIf}
FunctionEnd
!macro CheckApp
again:
  FindWindow $0 "HaptiDeck" "HaptiDeck"
  StrCmp $0 0 done
  MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "$(Busy)" /SD IDCANCEL IDRETRY again
  Abort
done:
!macroend
Function Runtime
  SetRegView 32
  ReadRegStr $0 HKLM "${WVKEY}" "pv"
  ${If} $0 == ""
  ${OrIf} $0 == "0.0.0.0"
    ReadRegStr $0 HKCU "${WVKEY}" "pv"
  ${EndIf}
  ${If} $0 == "0.0.0.0"
    StrCpy $0 ""
  ${EndIf}
  SetRegView 64
FunctionEnd
Section
  SetShellVarContext current
  SetRegView 64
  ${GetParameters} $R8
  ClearErrors
  ${GetOptions} $R8 "/EXTRACTONLY" $R9
  ${IfNot} ${Errors}
    StrCpy $R7 "extract"
  ${Else}
    !insertmacro CheckApp
!ifndef WITH_PRI
    ${If} ${FileExists} "$INSTDIR\HaptiDeckPRI.exe"
      MessageBox MB_OK|MB_ICONSTOP "$(OldPRI)" /SD IDOK
      SetErrorLevel 6
      Abort
    ${EndIf}
!endif
    Call Runtime
    ${If} $0 == ""
      InitPluginsDir
      SetOutPath "$PLUGINSDIR"
      SetCompress off
      File /oname=WebView2Runtime.exe "..\.build\tools\WebView2Runtime.exe"
      SetCompress auto
      ExecWait '"$PLUGINSDIR\WebView2Runtime.exe" /silent /install' $1
      Call Runtime
      ${If} $0 == ""
        MessageBox MB_OK|MB_ICONSTOP "$(ErrorWV)" /SD IDOK
        SetErrorLevel 5
        Abort
      ${EndIf}
    ${EndIf}
  ${EndIf}
!ifdef WITH_PRI
  ${If} $R7 != "extract"
  ${AndIf} $PriEnabled == ${BST_CHECKED}
    nsExec::ExecToLog '"$PLUGINSDIR\HaptiDeckPRI.exe" --prepare "$PriTarget" "$INSTDIR"'
    Pop $PriResult
    ${If} $PriResult != 0
      ${If} ${FileExists} "$INSTDIR\VST3\HaptiDeck.vst3\Contents\x86_64-win\HaptiDeck.vst3"
        ; Never replace a potentially loaded module on a failed upgrade.
        MessageBox MB_ICONSTOP|MB_OK "$(PriFailed)" /SD IDOK
        SetErrorLevel 6
        Abort
      ${Else}
        ; A newly detected conflict must not prevent first-time local use.
        StrCpy $PriEnabled ${BST_UNCHECKED}
        MessageBox MB_ICONEXCLAMATION|MB_OK "$(PriFailed)" /SD IDOK
      ${EndIf}
    ${EndIf}
  ${EndIf}
!endif
  SetOutPath "$INSTDIR"
  File "..\.build\windows\HaptiDeck.exe"
!ifdef WITH_PRI
  File "..\.build\windows\HaptiDeckPRI.exe"
!endif
  File "..\.build\windows\WebView2Loader.dll"
  File "..\.build\windows\SDL3.dll"
  File "..\.build\windows\Beat.wav"
  File "..\.build\windows\LICENSE"
  File "..\.build\windows\WaveBird-LICENSE.txt"
  File "..\.build\windows\SDL-LICENSE.txt"
  File "..\.build\windows\WebView2-LICENSE.txt"
  File "..\.build\windows\WebView2-NOTICE.txt"
  File "..\.build\windows\Pairing-Credits.txt"
  File "..\.build\windows\Opus-LICENSE.txt"
  File "..\.build\windows\dr_libs-LICENSE.txt"
  File "..\.build\windows\windows-rs.txt"
  ; Do not recursively search the build tree for matching plugin names.
  ; Old standalone builds must never appear alongside the verified bundle.
  SetOutPath "$INSTDIR\VST3\HaptiDeck.vst3\Contents\x86_64-win"
  File "..\.build\vst\HaptiDeck.vst3\Contents\x86_64-win\HaptiDeck.vst3"
  SetOutPath "$INSTDIR\VST3\HaptiDeck.vst3\Contents\Resources"
  File "..\.build\vst\HaptiDeck.vst3\Contents\Resources\moduleinfo.json"
  SetOutPath "$INSTDIR\VST3"
  File "..\.build\vst\Steinberg-LICENSE.txt"
  File "..\.build\vst\README.md"
!ifdef WITH_PRI
  SetOutPath "$INSTDIR\PRI"
  SetCompress off
  File "..\.build\PRI-release\PRISystemRack-Setup-1.0.1.exe"
  File "..\.build\PRI-release\source.zip"
  File "..\.build\PRI-release\JUCE.zip"
  SetCompress auto
  File "..\.build\PRI-release\AGPL-3.0.txt"
  File "pri\README.md"
!endif
  SetOutPath "$INSTDIR"
  ${If} $R7 != "extract"
    WriteUninstaller "$INSTDIR\Uninstall.exe"
    CreateShortcut "$DESKTOP\HaptiDeck.lnk" "$INSTDIR\HaptiDeck.exe"
    CreateShortcut "$SMPROGRAMS\HaptiDeck.lnk" "$INSTDIR\HaptiDeck.exe"
    WriteRegStr HKCU "${REGKEY}" "DisplayName" "HaptiDeck"
    WriteRegStr HKCU "${REGKEY}" "DisplayVersion" "1.0.0"
    WriteRegStr HKCU "${REGKEY}" "DisplayIcon" "$INSTDIR\HaptiDeck.exe"
    WriteRegStr HKCU "${REGKEY}" "InstallLocation" "$INSTDIR"
    WriteRegStr HKCU "${REGKEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
    WriteRegDWORD HKCU "${REGKEY}" "NoModify" 1
    WriteRegDWORD HKCU "${REGKEY}" "NoRepair" 1
!ifdef WITH_PRI
    ${If} $PriEnabled == ${BST_CHECKED}
      nsExec::ExecToLog '"$INSTDIR\HaptiDeckPRI.exe" --enable "$PriTarget"'
      Pop $PriResult
      ${If} $PriResult != 0
        MessageBox MB_OK|MB_ICONEXCLAMATION "$(PriFailed)" /SD IDOK
        SetErrorLevel 7
      ${Else}
        DetailPrint "$(PriReady)"
      ${EndIf}
    ${EndIf}
!endif
  ${EndIf}
SectionEnd
Section "Uninstall"
  SetShellVarContext current
  SetRegView 64
  !insertmacro CheckApp
!ifdef WITH_PRI
  ${If} ${FileExists} "$INSTDIR\PRI.enabled"
    MessageBox MB_OKCANCEL|MB_ICONEXCLAMATION "$(PriRemove)" /SD IDCANCEL IDOK release
    SetErrorLevel 8
    Abort
release:
    nsExec::ExecToLog '"$INSTDIR\HaptiDeckPRI.exe" --release'
    Pop $PriResult
    ${If} $PriResult != 0
      MessageBox MB_OK|MB_ICONSTOP "$(PriFailed)" /SD IDOK
      SetErrorLevel 8
      Abort
    ${EndIf}
  ${EndIf}
  Delete "$INSTDIR\HaptiDeckPRI.exe"
  Delete "$INSTDIR\PRI\PRISystemRack-Setup-1.0.1.exe"
  Delete "$INSTDIR\PRI\AGPL-3.0.txt"
  Delete "$INSTDIR\PRI\source.zip"
  Delete "$INSTDIR\PRI\JUCE.zip"
  Delete "$INSTDIR\PRI\README.md"
  RMDir "$INSTDIR\PRI"
!endif
  Delete "$DESKTOP\HaptiDeck.lnk"
  Delete "$SMPROGRAMS\HaptiDeck.lnk"
  Delete "$INSTDIR\HaptiDeck.exe"
  Delete "$INSTDIR\Beat.wav"
  Delete "$INSTDIR\SDL3.dll"
  Delete "$INSTDIR\WebView2Loader.dll"
  Delete "$INSTDIR\LICENSE"
  Delete "$INSTDIR\WaveBird-LICENSE.txt"
  Delete "$INSTDIR\SDL-LICENSE.txt"
  Delete "$INSTDIR\WebView2-LICENSE.txt"
  Delete "$INSTDIR\WebView2-NOTICE.txt"
  Delete "$INSTDIR\Pairing-Credits.txt"
  Delete "$INSTDIR\Opus-LICENSE.txt"
  Delete "$INSTDIR\dr_libs-LICENSE.txt"
  Delete "$INSTDIR\windows-rs.txt"
  Delete "$INSTDIR\VST3\HaptiDeck.vst3\Contents\x86_64-win\HaptiDeck.vst3"
  Delete "$INSTDIR\VST3\HaptiDeck.vst3\Contents\Resources\moduleinfo.json"
  Delete "$INSTDIR\VST3\Steinberg-LICENSE.txt"
  Delete "$INSTDIR\VST3\README.md"
  RMDir "$INSTDIR\VST3\HaptiDeck.vst3\Contents\x86_64-win"
  RMDir "$INSTDIR\VST3\HaptiDeck.vst3\Contents\Resources"
  RMDir "$INSTDIR\VST3\HaptiDeck.vst3\Contents"
  RMDir "$INSTDIR\VST3\HaptiDeck.vst3"
  RMDir "$INSTDIR\VST3"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "${REGKEY}"
SectionEnd
