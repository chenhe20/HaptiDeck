import Foundation

enum DeckLanguage:String,CaseIterable {
    case system, chinese="zh-Hans", english="en"
    static let key="displayLanguage"
    static var selected:DeckLanguage {
        get {DeckLanguage(rawValue:UserDefaults.standard.string(forKey:key) ?? "") ?? .chinese}
        set {UserDefaults.standard.set(newValue.rawValue,forKey:key)}
    }
    var usesEnglish:Bool {
        self == .english || (self == .system && Locale.preferredLanguages.first?.hasPrefix("zh") != true)
    }
    var title:String {
        switch self {
        case .system:return ui("跟随系统")
        case .chinese:return "简体中文"
        case .english:return "English"
        }
    }
    static let text:[String:String]=[
        "手柄打开失败":"Controller unavailable","跟随系统":"System Default","语言":"Language","设置":"Settings","连接手柄":"Connect Controller",
        "退出 HaptiDeck":"Quit HaptiDeck","音乐触感":"Music Haptics","开启音乐触感":"Start Haptics",
        "停止所有效果":"Stop All Effects","跟随系统音乐":"Follow system audio","返回":"Back",
        "触感":"Haptics","声光":"Sound & Light","演奏":"Play","触感微调":"Fine-tune Haptics",
        "震动强度":"Strength","自适应扳机":"Adaptive Triggers","DJ 互动":"DJ Mix","体感":"Motion",
        "左手挥回":"Flick left hand","右手挥回":"Flick right hand",
        "双腕外翻":"Roll out","开声场":"Widen","单手横甩":"Flick sideways","传拍":"Pass",
        "回正恢复低音":"Return flat for bass","左手震动后挥回":"On buzz, flick left hand",
        "右手震动后挥回":"On buzz, flick right hand","接住了":"Caught","低音回归":"Bass back",
        "调高演奏音量":"Raise performance volume","开启 DJ 和体感，试试双手接拍":"Enable DJ Mix and Motion to pass beats",
        "声场":"Width","右手接拍":"Catch R","左手接拍":"Catch L","← 倒放":"← Reverse","倒放 →":"Reverse →",
        "鼓点冲击":"Punch","低音厚度":"Bass","清脆度":"Crispness","节奏密度":"Density","空间震动":"Stereo",
        "低音滑行":"Glide","扳机力度":"Resistance","灯光":"Light Bar","亮度":"Brightness","扬声器":"Speaker",
        "关闭":"Off","低音余震":"Bass Echo","空间声":"Spatial Audio","空间声（暂停）":"Spatial Audio (Paused)",
        "音量":"Volume","外放音量":"Speaker","扳机乐器":"Trigger Instruments","体感乐器":"Motion Instruments",
        "音色":"Sound","灵敏度":"Sensitivity","演奏音量":"Level","触感延后":"Delay","蓝牙输出":"Bluetooth",
        "自动":"Auto","波形":"Waveform","普通震动":"Rumble","测试":"Test","停止":"Stop","握把":"Grips",
        "灯条":"Light","试音":"Audio","按键":"Buttons","重试混音":"Retry","手柄":"Controller",
        "按":"Press","键连接":"to connect","连接指南":"Setup","连接":"Connect","未连接":"Offline",
        "已连接":"Connected","搜索中":"Searching","自由试奏":"Jam","结束试奏":"End Jam","试奏":"Jam",
        "选择手柄型号":"Choose a controller","单独演奏手柄乐器。":"Play without background music.",
        "左":"Left","右":"Right","允许蓝牙访问":"Allow Bluetooth","打开蓝牙设置":"Bluetooth Settings",
        "完成":"Done","一键连接":"Connect","重新搜索":"Scan Again","取消搜索":"Stop Scanning",
        "断开连接":"Disconnect","配对另一只":"Pair Other Side","在「附近的设备」中选择 ":"In Nearby Devices, select ",
        "允许 HaptiDeck 使用蓝牙后即可直连。":"Allow Bluetooth access to connect directly.",
        "关机后按住 Create + PS，直到灯条快闪。":"With the controller off, hold Create + PS until the light bar flashes quickly.",
        "取下手柄，长按内侧 SYNC 键直到指示灯滚动。连接两只时，左右各长按一次。":"Detach each Joy-Con. Hold SYNC on the inside edge until the lights cycle. Repeat for the other side.",
        "取下手柄，长按导轨上的 SYNC 键直到指示灯滚动。在系统蓝牙中分别配对左右手柄。":"Detach each Joy-Con. Hold SYNC on the rail until the lights cycle, then pair each side in Bluetooth settings.",
        "长按 USB-C 旁的 SYNC 键直到指示灯滚动。":"Hold SYNC beside the USB-C port until the lights cycle.",
        "调整两侧握把的震动力度。":"Adjust vibration in both grips.",
        "L2 随低音加重，R2 跟鼓点弹动。":"L2 resists on bass notes. R2 pulses with the beat.",
        "用摇杆滑音、滤波，肩键切片，ZL / ZR 变调。\n影响所有系统声音，包括通话和通知。":"Bend and filter with the sticks, slice with the bumpers and shift pitch with ZL / ZR. Affects all audio, including calls and alerts.",
        "下挥击鼓，双手齐挥合击。\n开启 DJ 后，双腕外翻展开声场，回正收拢。\n单手横甩传拍，另一手震动时甩回倒放。":"Drum down or clap together.\nWith DJ on, roll both wrists out to widen the sound. Return to close.\nFlick sideways to pass. Flick back on the buzz to reverse.",
        "增强底鼓起音的冲击感。":"Accentuate the start of each kick.",
        "调整低音尾音的震动力度。":"Adjust how strongly bass notes linger.",
        "增强高频震动和右侧敲击感。":"Boost fine vibrations and right-side taps.",
        "调高可感受更密的鼓点。":"Raise to feel more beats.",
        "让震动随声音左右移动。":"Follow the stereo image across the grips.",
        "低音升降时，震动随之滑动。":"Follow changes in bass pitch.",
        "调整扳机阻力和弹动力度。":"Adjust trigger resistance and kickback.",
        "灯条随重拍闪烁，混音越强越偏玫红。":"Flash on beats and shift to pink as the mix gets stronger.",
        "调整灯条亮度。":"Adjust light bar brightness.",
        "低音余震为重拍加回响。\n空间声外放所有系统声音，需关闭演奏页的三个开关。":"Bass Echo adds a tail to kicks. Spatial Audio plays all system audio through the controller. Turn off all three Play switches to use it.",
        "调整低音余震和演奏的音量。":"Set the level of Bass Echo and instruments.",
        "调整手柄外放音量。使用耳机时仍会外放。":"Set speaker volume. The controller is audible even with headphones.",
        "触摸板滑动搓碟，按下刹车。\n按住 L3 / R3 倾斜，加入混响或回声。\n左杆滑音，右杆扫频，L1 / R1 循环。\n□ 打碟　× 下坠　○ 回声　△ 三连切片\n影响所有系统声音，包括通话和通知。":"Swipe to scratch, press to brake. Hold L3 / R3 and tilt for reverb or echo. Sticks bend and filter. L1 / R1 loop.\n□ Scratch   × Drop   ○ Echo   △ Triplets\nAffects all audio, including calls and alerts.",
        "L2 弹贝斯，R2 弹合成音。":"Play bass on L2 and synth on R2.",
        "甩腕敲击，动作越快声音越响。":"Flick your wrist. Faster strikes sound louder.",
        "选择甩腕时的打击乐音色。":"Pick a percussion sound for wrist strikes.",
        "调高后，轻转手腕即可触发。":"Raise to trigger lighter movements.",
        "同步调整演奏音量、混音深度和低音余震。":"Set instrument level, mix depth and Bass Echo together.",
        "震动早于声音时调高。每台播放设备单独保存。":"Increase if vibration arrives early. Saved per output device.",
        "自动优先使用波形，蓝牙拥堵或外放时切换为普通震动。":"Auto uses waveforms, switching to rumble for speaker playback or Bluetooth congestion.",
        "测试握把震动、灯条或扬声器。":"Test the grips, lights or speaker.","测试手柄震动。":"Test controller vibration.",
        "全部按键已响应。":"All buttons responded.","待按下\n":"Still to press\n",
        "下沿显示左右震动。":"The lower bars show both grips. ","下沿显示滤波范围。":"The lower bar shows the filter range. ",
        "右侧相位 %+.2f":"Phase %+.2f","启动中":"Starting","测试中":"Testing","原声":"Dry",
        "连接混音中":"Starting mixer","混音中":"Mixing","试奏中":"Jam","等待音乐":"Waiting for audio",
        "等待连接":"Waiting for controller","等待搜索":"Ready to scan","正在连接":"Connecting",
        "正在启动蓝牙":"Starting Bluetooth","等待手柄输入":"Waiting for input","蓝牙已连接":"Bluetooth connected",
        "按 PS 键连接":"Press PS to connect","DualSense 已断开，按 PS 键连接":"DualSense disconnected. Press PS to connect.",
        "请先连接蓝牙":"Connect via Bluetooth","蓝牙未开启或不可用":"Bluetooth off or unavailable",
        "请在隐私设置中允许蓝牙":"Allow Bluetooth in Privacy settings","搜索中 · 请长按顶部 SYNC":"Hold SYNC on top",
        "搜索中 · 长按内侧 SYNC":"Hold the inner SYNC button","正在启用 HD 震动 2":"Starting HD Rumble 2",
        "已连接 · 临时会话":"Connected for this session","连接超时，请重新配对":"Timed out. Pair again.",
        "未能完成测试，请检查蓝牙连接":"Test failed. Check Bluetooth.",
        "原声 · 混音未连接":"Dry · Mixer offline","原声 · 混音自动重试中":"Dry · Reconnecting",
        "手柄输出中断 · 正在重试":"Output interrupted · Retrying","发送失败 · 重试中":"Send failed · Retrying",
        "蓝牙拥堵 · 已自动转普通震动":"Bluetooth busy · Using rumble","蓝牙拥堵 · 手柄外放稍后重试":"Bluetooth busy · Retrying speaker",
        "音频编码失败":"Audio encoding failed","体感无信号":"No motion data","就绪":"Ready",
        "Drill · 三连镲":"Drill · Hi-hat triplets","Drill · 短闭镲":"Drill · Closed hat","干边击":"Dry rimshot",
        "暗色金属铃":"Dark bell","木鱼":"Woodblock","左手":"Left","右手":"Right","边击＋镲":"Rim + hat",
        "左手甩腕":"Left wrist","右手甩腕":"Right wrist","双手合击":"Clap","接力 · 三连切片":"Relay · Triplets",
        "接力 · 四分之一拍":"Relay · ¼ beat","三连切片":"Triplets","三连镲":"Hat triplets","四分之一拍循环":"¼-beat loop",
        "四分之一拍":"¼ beat","半拍循环":"½-beat loop","升调":"Pitch up","降调":"Pitch down","低通":"Low-pass","高通":"High-pass",
        "升五度":"Up a fifth","升八度":"Octave up","降八度":"Octave down","降四度":"Down a fourth",
        "倾斜回声":"Tilt echo","倾斜混响":"Tilt reverb","长回声":"Long echo","短回声":"Short echo",
        "搓碟 ▶":"Scratch ▶","搓碟 ◀":"Scratch ◀","慢放":"Slow","拍手":"Clap","刹车":"Brake","静音":"Silent",
        "留白":"Break","蓄力":"Build","律动":"Groove","重拍回归":"Drop","铺陈":"Intro","上升音":"Riser","下坠":"Drop",
        "底鼓":"Kick","贝斯":"Bass","合成音":"Synth","闷击":"Mute","闭镲":"Closed hat","边击":"Rim","回拉":"Pull",
        "军鼓":"Snare","打碟":"Scratch","吊镲":"Crash","金属铃":"Bell","倒带":"Rewind","爬升":"Rise",
        "上滑音":"Bend up","下滑音":"Bend down","连鼓":"Roll","连镲":"Hats","叠拍手":"Claps",
        "快倒":"Reverse","快推":"Forward","混响":"Reverb","回声":"Echo","滑音":"Bend","触摸板":"Touchpad","截屏":"Capture","上滑":"Swipe up","下滑":"Swipe down","高音":"High","低音":"Low",
        "当前设备不支持双声道混音":"Stereo mixing unavailable","当前音频格式不支持":"Unsupported audio format",
        "无法隔离回放":"Cannot isolate playback","触板":"Touchpad","麦克风":"Mic","选项":"Options","创建":"Create"
    ]
}

// Display only. Device identifiers, stored options and engine status codes remain unchanged.
func ui(_ value:String)->String {
    guard DeckLanguage.selected.usesEnglish else{return value}
    if let text=DeckLanguage.text[value]{return text}
    if value.hasPrefix("左 · ") || value.hasPrefix("右 · ") {
        return (value.hasPrefix("左") ? "L · ":"R · ")+ui(String(value.dropFirst(4)))
    }
    if value.contains("请检查系统音频录制权限"){return "Check System Audio Recording permission in Privacy settings."}
    for prefix in ["声场","手柄打开失败","混响","回声","滑音","高音","低音","混音中","就绪"] where value.hasPrefix(prefix) {
        return (DeckLanguage.text[prefix] ?? "Controller unavailable")+value.dropFirst(prefix.count)
    }
    return value
}
