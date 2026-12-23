Var PriEnabled
Var PriChoiceState
Var PriCheck
Var PriTarget
Var PriName
Var PriResult
LangString PriTitle ${LANG_SIMPCHINESE} "系统声音实时混音"
LangString PriTitle ${LANG_ENGLISH} "Live system mix"
LangString PriSubtitle ${LANG_SIMPCHINESE} "可选组件 · PRI System Rack 1.0.1"
LangString PriSubtitle ${LANG_ENGLISH} "Optional component · PRI System Rack 1.0.1"
LangString PriChoice ${LANG_SIMPCHINESE} "启用系统混音（需要管理员授权，会降低 Windows 音频保护）"
LangString PriChoice ${LANG_ENGLISH} "Enable system mix (requires admin approval and reduces Windows audio protection)"
LangString PriInfo ${LANG_SIMPCHINESE} "默认播放设备　$PriName$\r$\n$\r$\n自动加载 HaptiDeck 插件，不改路由或播放器音量。升级时会重启专用 PRI 机架。需要管理员批准，声音会短暂停顿，PRI 会备份并替换此设备原有音效。$\r$\n$\r$\nPRI 和它的 APO 未签名。官方安装程序会降低整台电脑的 Windows 音频保护，允许加载未签名音效，受保护媒体可能无法播放。卸载后该设置仍保留。$\r$\n$\r$\n取消勾选仍可使用本地混音和手柄触感。"
LangString PriInfo ${LANG_ENGLISH} "Default output   $PriName$\r$\n$\r$\nLoads HaptiDeck without rerouting or changing player volumes. Requires admin approval. Audio pauses briefly. PRI backs up and replaces this device's effects. Upgrades restart the dedicated rack.$\r$\n$\r$\nPRI and its APO are unsigned. Its installer weakens Windows audio protection system-wide to allow unsigned effects. Protected media may fail. This setting persists after uninstall.$\r$\n$\r$\nUncheck for local mixing and haptics only."
LangString PriUnavailable ${LANG_SIMPCHINESE} "找不到支持系统音效的默认输出。此次仅安装 HaptiDeck。"
LangString PriUnavailable ${LANG_ENGLISH} "No compatible default output found. Only HaptiDeck will be installed."
LangString PriFailed ${LANG_SIMPCHINESE} "系统混音暂时不可用。请检查播放设备和管理员授权，再从设置中重试。若已运行 PRI 安装程序，音频保护设置可能已改变。"
LangString PriFailed ${LANG_ENGLISH} "System mix is unavailable. Check your output and administrator approval, then retry in Settings. If PRI setup ran, audio protection may already have changed."
LangString PriReady ${LANG_SIMPCHINESE} "已验证 PRI 加载了 HaptiDeck 插件。播放系统声音后可使用手柄混音。"
LangString PriReady ${LANG_ENGLISH} "Verified HaptiDeck inside PRI. Play system audio to mix with your controller."
LangString PriRemove ${LANG_SIMPCHINESE} "将关闭专用机架并恢复由本安装包接管的设备音效，可能短暂断音。PRI 程序及 Windows 音频保护设置将保留。是否继续？"
LangString PriRemove ${LANG_ENGLISH} "Close the dedicated rack and restore effects on the device attached by this installer? Audio may pause. PRI and Windows audio protection settings will remain."
Function PriChoiceChanged
  Pop $0
  ${NSD_GetState} $0 $PriChoiceState
FunctionEnd
Function PriPage
  !insertmacro MUI_HEADER_TEXT "$(PriTitle)" "$(PriSubtitle)"
  InitPluginsDir
  SetOutPath "$PLUGINSDIR"
  File /oname=HaptiDeckPRI.exe "..\.build\windows\HaptiDeckPRI.exe"
  nsExec::ExecToLog '"$PLUGINSDIR\HaptiDeckPRI.exe" --plan'
  Pop $PriResult
  StrCpy $PriEnabled 0
  StrCpy $PriCheck 0
  nsDialogs::Create 1018
  Pop $0
  ${If} $0 == error
    Abort
  ${EndIf}
  ${If} $PriResult == 0
    ReadINIStr $PriTarget "$PLUGINSDIR\pri-plan.ini" "device" "id"
    ReadINIStr $PriName "$PLUGINSDIR\pri-plan.ini" "device" "name"
    ${NSD_CreateLabel} 0 0 100% 113u "$(PriInfo)"
    Pop $0
    ${NSD_CreateCheckbox} 0 116u 100% 20u "$(PriChoice)"
    Pop $PriCheck
    ; Default applies only when a compatible output was shown. Remember
    ; explicit opt-outs when returning to this page with the Back button.
    ${If} $PriChoiceState != "${BST_UNCHECKED}"
      ${NSD_Check} $PriCheck
    ${EndIf}
    ${NSD_OnClick} $PriCheck PriChoiceChanged
  ${Else}
    ${NSD_CreateLabel} 0 0 100% 75u "$(PriUnavailable)"
    Pop $0
  ${EndIf}
  nsDialogs::Show
FunctionEnd
Function PriLeave
  ${If} $PriCheck != 0
    ${NSD_GetState} $PriCheck $PriEnabled
  ${EndIf}
FunctionEnd
