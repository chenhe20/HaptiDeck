import AppKit
import SwiftUI

let ice=Color(red:0.64,green:0.77,blue:1)
let lilac=Color(red:0.76,green:0.69,blue:1)
let graphite=Color(red:0.091,green:0.096,blue:0.122)

final class Model: ObservableObject {
    @Published var meter=Meter()
    @Published var pad:Pad = .sony
    @Published var options=Options()
    @Published var delay=0.0
    @Published var route = try? Route.current()
    @Published var pending=false
    private let engine=Session()
    private let prefs=UserDefaults.standard
    var icon:((Bool)->Void)?
    private var configKey:String {"options."+pad.rawValue}
    private var delayKey:String {"delay."+pad.rawValue+"."+(route?.uid ?? "default")}
    init(){
        pad = Pad(rawValue:prefs.string(forKey:"pad") ?? "") ?? .sony
        load()
        engine.update={ [weak self] reading in
            guard let self else{return}
            self.meter=reading;self.pending=false
            self.icon?(reading.running || reading.practice || reading.testing)
            if let next=reading.route, next != self.route {self.route=next;self.loadDelay()}
        }
    }
    func loadDelay(){
        delay=min(300,max(0,prefs.double(forKey:delayKey)))
        engine.configure(options,Int(delay))
    }
    func load(){
        options=prefs.data(forKey:configKey).flatMap{try? JSONDecoder().decode(Options.self,from:$0)} ?? Options.initial(for:pad)
        loadDelay()
    }
    func save(){
        engine.configure(options,Int(delay))
        prefs.set(try? JSONEncoder().encode(options),forKey:configKey)
        prefs.set(delay,forKey:delayKey)
    }
    func choose(_ next:Pad){
        let resume=meter.running
        engine.stop();pad=next;prefs.set(next.rawValue,forKey:"pad");load()
        if resume {enable()}
    }
    func connect(_ next:Pad){
        guard !pending,!meter.testing,!meter.practice else{return}
        let resume=meter.running
        if next != pad {choose(next)}
        else if resume && next.directBLE {engine.rescan()}
        if !resume {engine.start(next,test:false,linkOnly:true)}
    }
    func enable(test:Bool=false,lightTest:Bool=false,speakerTest:Bool=false,practice:Bool=false){
        pending=true;route=try? Route.current();loadDelay()
        engine.start(pad,test:test,lightTest:lightTest,speakerTest:speakerTest,practice:practice)
    }
    func retryMix(){engine.retryMix()}
    func off(){engine.stop()}
    func cancelTest(){engine.cancelTest()}
    func quit(){engine.terminate()}
}
extension Model {
    var effectsActive:Bool {
        get {meter.running || meter.practice || meter.testing || pending}
        set {
            guard newValue != effectsActive else {return}
            if newValue {enable()} else {off()}
        }
    }
}
// A menu-bar popover can be non-key. The system switch and slider then draw
// their "on" color as graphite even though editing is still possible.
private struct DeckSwitch:ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration:Configuration)->some View {
        let height:CGFloat=20
        let width:CGFloat=36
        return Button {configuration.isOn.toggle()} label:{
            Capsule().fill(configuration.isOn ? ice:Color.white.opacity(0.24))
                .frame(width:width,height:height)
                .overlay(alignment:configuration.isOn ? .trailing:.leading){
                    Circle().fill(configuration.isOn ? Color(red:0.09,green:0.111,blue:0.19):Color.white)
                        .frame(width:height-4,height:height-4).padding(2)
                }
                .animation(reduceMotion ? nil:.easeOut(duration:0.13),value:configuration.isOn)
                .frame(height:30).contentShape(Rectangle())
        }.buttonStyle(.plain)
         .accessibilityRepresentation {
             Toggle(isOn:configuration.$isOn){configuration.label}.toggleStyle(.switch)
         }
    }
}

// Keep AppKit's tracking, keyboard control and accessibility for each slider.
private final class DeckSliderCell:NSSliderCell {
    override func drawKnob(_ knobRect:NSRect){
        let knob=NSRect(x:knobRect.midX-7,y:knobRect.midY-7,width:14,height:14)
        NSColor.white.setFill()
        NSBezierPath(ovalIn:knob).fill()
    }
    override func drawBar(inside rect:NSRect,flipped:Bool){
        let knob=knobRect(flipped:flipped)
        let bar=NSRect(x:rect.minX+knob.width/2,y:rect.midY-2,width:rect.width-knob.width,height:4)
        NSColor.white.withAlphaComponent(0.24).setFill()
        NSBezierPath(roundedRect:bar,xRadius:2,yRadius:2).fill()
        var fill=bar
        fill.size.width=max(0,min(bar.width,knob.midX-bar.minX))
        NSColor(ice).setFill()
        NSBezierPath(roundedRect:fill,xRadius:2,yRadius:2).fill()
    }
}
private final class TrackingSlider:NSSlider {
    private var grabOffset:CGFloat=0
    private func track(_ event:NSEvent,starting:Bool=false){
        guard isEnabled,let cell=cell as? NSSliderCell else{return}
        let pointer=convert(event.locationInWindow,from:nil).x
        let knob=cell.knobRect(flipped:isFlipped)
        if starting {grabOffset=abs(pointer-knob.midX)<=7 ? pointer-knob.midX:0}
        let travel=max(1,bounds.width-knob.width)
        let fraction=min(1,max(0,(pointer-grabOffset-knob.width/2)/travel))
        let next=minValue+fraction*(maxValue-minValue)
        if next != doubleValue {
            doubleValue=next
            sendAction(action,to:target)
        }
    }
    override func mouseDown(with event:NSEvent){track(event,starting:true)}
    override func mouseDragged(with event:NSEvent){track(event)}
    override func mouseUp(with event:NSEvent){track(event);grabOffset=0}
}
private struct DeckSlider:NSViewRepresentable {
    let title:String
    @Binding var value:Double
    var maximum:Double=1
    var step:Double=0
    final class Coordinator:NSObject {
        var slider:DeckSlider
        init(_ slider:DeckSlider){self.slider=slider}
        @objc func change(_ sender:NSSlider){
            let step=slider.step
            let value=step>0 ? (sender.doubleValue/step).rounded()*step:sender.doubleValue
            sender.doubleValue=value
            slider.value=value
        }
    }
    func makeCoordinator()->Coordinator {Coordinator(self)}
    func makeNSView(context:Context)->NSSlider {
        let view=TrackingSlider()
        view.focusRingType = .none
        view.cell=DeckSliderCell()
        view.controlSize = .small
        view.target=context.coordinator
        view.action=#selector(Coordinator.change)
        view.isContinuous=true
        view.setContentHuggingPriority(.defaultLow,for:.horizontal)
        return view
    }
    func updateNSView(_ view:NSSlider,context:Context){
        context.coordinator.slider=self
        view.setAccessibilityLabel(ui(title))
        if view.maxValue != maximum {view.maxValue=maximum}
        if view.doubleValue != value {view.doubleValue=value}
    }
}
// The status popover can be visible while another app is active.
final class HelpRegion:NSView {
    var changed:((Bool)->Void)?
    override init(frame:NSRect) {
        super.init(frame:frame)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.inVisibleRect,.mouseEnteredAndExited,.activeAlways],owner:self,userInfo:nil))
    }
    required init?(coder:NSCoder){nil}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    override func mouseEntered(with event:NSEvent){changed?(true)}
    override func mouseExited(with event:NSEvent){changed?(false)}
}
private struct HelpTracking:NSViewRepresentable {
    let changed:(Bool)->Void
    func makeNSView(context:Context)->HelpRegion {HelpRegion(frame:.zero)}
    func updateNSView(_ view:HelpRegion,context:Context){view.changed=changed}
}
private struct HelpAnchor:PreferenceKey {
    struct Hint {
        let bounds:Anchor<CGRect>
        let text:String
    }
    static let defaultValue:[String:Hint]=[:]
    static func reduce(value:inout [String:Hint],nextValue:()->[String:Hint]){
        value.merge(nextValue(),uniquingKeysWith:{_,last in last})
    }
}
// Input reports contain physical buttons, even if macOS has a custom layout.
// Resolve by hardware instead of using the user's remapped logical A/B names.
struct PadGlyph:View {
    let key:KeyStroke
    let pad:Pad
    let latest:Bool
    private var i:Int {key.index}
    private var sony:Bool {pad == .sony}
    private var paint:Color {latest ? ice:.white.opacity(0.84)}

    var symbol:String? {
        switch i {
        case 0...3:
            return (sony ? ["square","xmark","circle","triangle"]:["y","b","a","x"])[i]+".circle"
        case 4...7:
            let direction=["up","right","down","left"][i-4]
            return pad.isJoy ? "arrowtriangle."+direction+".circle":"dpad."+direction+".filled"
        case 8,9: return (i==8 ? "l":"r")+(sony ? "1":"")+".button.roundedbottom.horizontal"
        case 10,11: return (sony ? (i==10 ? "l2":"r2"):(i==10 ? "zl":"zr"))+".button.roundedtop.horizontal"
        case 12: return sony ? nil:"minus"
        case 13: return sony ? "line.3.horizontal":"plus"
        case 14,15:
            if sony {return i==14 ? "l3.button.angledbottom.horizontal.left":"r3.button.angledbottom.horizontal.right"}
            return i==14 ? "l.joystick.press.down":"r.joystick.press.down"
        case 16:return sony ? "playstation.logo":"house.circle"
        case 18:return "mic.slash"
        default:return nil
        }
    }
    // Dedicated hardware markings with no matching system symbol.
    @ViewBuilder private var hardware:some View {
        if i==19 || i==20 {
            Text(i==19 ? "SL":"SR").font(.system(size:10,weight:.bold,design:.rounded))
                .frame(width:22,height:14).overlay(Capsule().strokeBorder(lineWidth:1.45))
        } else if i==12 {
            Path { p in
                for side in -1...1 {
                    p.move(to:CGPoint(x:10+side*4,y:15))
                    p.addLine(to:CGPoint(x:10+side*8,y:side==0 ? 2:6))
                }
            }.stroke(style:StrokeStyle(lineWidth:2,lineCap:.round)).frame(width:20,height:18)
        } else if sony {
            RoundedRectangle(cornerRadius:3.5).strokeBorder(lineWidth:1.5).frame(width:23,height:15)
                .overlay {Canvas {ctx,_ in
                    for y in 0...2 {for x in 0...4 {
                        ctx.fill(Path(ellipseIn:CGRect(x:4+CGFloat(x)*3.5,y:4+CGFloat(y)*3,width:1.3,height:1.3)),with:.color(paint))
                    }}
                }}
        } else {
            RoundedRectangle(cornerRadius:3).strokeBorder(lineWidth:1.6).frame(width:17,height:17)
                .overlay(Circle().strokeBorder(lineWidth:1.55).frame(width:10,height:10))
        }
    }
    private func stickCap(_ left:Bool,direction:Int?=nil)->some View {
        ZStack {
            Circle().fill(paint).frame(width:15,height:15)
            Text(left ? "L":"R").font(.system(size:10,weight:.bold,design:.rounded))
                .foregroundStyle(graphite)
            if let d=direction {
                Path { p in
                    p.move(to:CGPoint(x:6.5,y:3.75))
                    p.addLine(to:CGPoint(x:10,y:0))
                    p.addLine(to:CGPoint(x:13.5,y:3.75))
                    p.closeSubpath()
                }
                .frame(width:20,height:24)
                .rotationEffect(.degrees(Double(d)*90))
            }
        }.frame(width:24,height:20)
    }
    @ViewBuilder private func motion(_ mark:GestureMark)->some View {
        switch mark {
        case let .stick(left,d):
            stickCap(left,direction:d)
        case let .swipe(right):
            RoundedRectangle(cornerRadius:3.5).strokeBorder(lineWidth:1.4).frame(width:23,height:15)
                .overlay(Image(systemName:right ? "arrow.right":"arrow.left").font(.system(size:10,weight:.bold)))
        case let .wrist(left):
            stickCap(left)
        case let .tilt(verb):
            Image(systemName:verb ? "rotate.left":"rotate.right").font(.system(size:15,weight:.semibold))
        }
    }
    var body:some View {
        Group {
            if let mark=key.gesture {motion(mark)}
            else if let symbol {
                Image(systemName:symbol).resizable().symbolRenderingMode(.monochrome)
                    .symbolVariant(latest && (i<4 || (8...11).contains(i) || (pad.isJoy && (4...7).contains(i))) ? .fill:.none)
                    .scaledToFit().fontWeight(.medium)
                    .frame(maxWidth:i==12 || i==13 ? 16:25,maxHeight:i==12 || i==13 ? 15:19)
            } else {hardware}
        }
        .frame(width:25,height:20)
        .scaleEffect(0.72)
        .foregroundStyle(paint)
        .accessibilityElement(children:.ignore).accessibilityLabel(ui(key.title(pad)))
    }
}

// The guide can be browsed without changing the active controller.
extension Pad {
    var pairingAsset:String {
        switch self {
        case .sony:return "DualSense"
        case .joy2:return "Joy2"
        case .joy:return "Joy"
        case .pro:return "Pro2"
        case .classic:return "Pro"
        }
    }
    var pairingHint:String {
        switch self {
        case .sony:return "关机后按住 Create + PS，直到灯条快闪。"
        case .joy2:return "取下手柄，长按内侧 SYNC 键直到指示灯滚动。连接两只时，左右各长按一次。"
        case .joy:return "取下手柄，长按导轨上的 SYNC 键直到指示灯滚动。在系统蓝牙中分别配对左右手柄。"
        case .pro,.classic:return "长按 USB-C 旁的 SYNC 键直到指示灯滚动。"
        }
    }
}

private struct PairingArt:View {
    let pad:Pad
    private static let images:[Pad:NSImage]=Dictionary(uniqueKeysWithValues:Pad.allCases.compactMap { pad -> (Pad,NSImage)? in
        guard let path=Bundle.main.url(forResource:pad.pairingAsset,withExtension:"png",subdirectory:"Pairing"),
              let image=NSImage(contentsOf:path) else{return nil}
        return (pad,image)
    })
    private func marker(_ x:CGFloat,_ y:CGFloat,_ text:String,_ dx:CGFloat=0,_ dy:CGFloat = -22)->some View {
        Circle().stroke(.black.opacity(0.8),lineWidth:4)
            .overlay(Circle().stroke(Color.white,lineWidth:1.8))
            .frame(width:18,height:18)
            .overlay {
                Text(text).font(.system(size:10,weight:.bold,design:.rounded)).fixedSize()
                    .foregroundStyle(graphite).padding(.horizontal,6).padding(.vertical,2)
                    .background(ice,in:Capsule()).offset(x:dx,y:dy)
            }.position(x:x,y:y)
    }
    var body:some View {
        ZStack {
            if let image=Self.images[pad] {
                Image(nsImage:image).resizable().scaledToFit().frame(width:280,height:140)
                if pad.isJoy {
                    let x:CGFloat=pad == .joy2 ? 166:155
                    marker(x,38,"SYNC",0,-25)
                    marker(x,104,"SYNC",0,25)
                } else if pad == .sony {
                    marker(100,29,"Create",-39,-9)
                    marker(140,71,"PS",0,23)
                } else {marker(159,72,"SYNC",0,23)}
            } else {
                Image(systemName:"gamecontroller").font(.system(size:54)).foregroundStyle(ice)
            }
        }.frame(width:280,height:140)
         .frame(maxWidth:.infinity).padding(.vertical,8)
         .background(RadialGradient(colors:[ice.opacity(0.12),.black.opacity(0.19)],center:.center,startRadius:0,endRadius:165),in:RoundedRectangle(cornerRadius:10))
         .accessibilityHidden(true)
    }
}

private struct ConnectionPage:View {
    @ObservedObject var model:Model
    let pad:Pad
    let done:()->Void
    private var m:Meter {model.meter}
    private var selected:Bool {pad==model.pad}
    private var linked:Bool {selected && m.connected}
    private var searching:Bool {selected && (m.linkOnly || m.running || m.testing || m.practice)}
    private var needsAccess:Bool {searching && m.bluetoothIssue == .access}
    private var bluetoothOff:Bool {searching && m.bluetoothIssue == .off}
    private var title:String {
        if needsAccess {return "允许蓝牙访问"}
        if bluetoothOff {return "打开蓝牙设置"}
        if linked {return m.linkOnly ? "开启音乐触感":"完成"}
        if !pad.directBLE {return "打开蓝牙设置"}
        if searching {return m.linkOnly ? "取消搜索":"重新搜索"}
        return "一键连接"
    }
    private func bluetooth(){
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.BluetoothSettings")!)
    }
    private func connect(){
        if needsAccess {
            NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!)
        } else if bluetoothOff {bluetooth()}
        else if linked {
            if m.linkOnly {model.enable()}
            done()
        } else if pad.directBLE && searching && m.linkOnly {model.off()}
        else {
            model.connect(pad)
            if !pad.directBLE {bluetooth()}
        }
    }
    private func side(_ label:String,_ ready:Bool)->some View {
        let ok=selected && ready
        return Label(ui(label)+" · "+ui(ok ? "已连接":searching ? "搜索中":"未连接"),systemImage:ok ? "checkmark.circle.fill":"circle")
            .foregroundStyle(ok ? ice:Color.secondary)
    }
    var body:some View {
        VStack(spacing:14) {
            PairingArt(pad:pad)
            Text(ui(pad.pairingHint)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,alignment:.leading)
            HStack(spacing:18){
                if needsAccess || bluetoothOff {Text(ui(m.linkStatus)).foregroundStyle(lilac)}
                else if pad.isJoy {
                    side("左",m.leftReady);side("右",m.rightReady)
                } else if linked {Label(ui("已连接"),systemImage:"checkmark.circle.fill").foregroundStyle(ice)}
                else if searching && pad.directBLE {Text(ui(m.linkStatus)).foregroundStyle(ice)}
                else if !pad.directBLE {Text(ui("在「附近的设备」中选择 ")+(pad == .sony ? "DualSense Wireless Controller":"Pro Controller")).lineLimit(2)}
                else {Text(ui("允许 HaptiDeck 使用蓝牙后即可直连。"))}
            }.font(.system(size:12)).foregroundStyle(.secondary).frame(minHeight:18)
            Button(action:connect) {
                Text(ui(title)).font(.system(size:13,weight:.semibold)).foregroundStyle(graphite)
                    .frame(maxWidth:.infinity).frame(height:34).background(ice,in:RoundedRectangle(cornerRadius:8))
            }.buttonStyle(.plain).disabled(model.pending || m.testing || m.practice)
            let addSide=linked && pad == .joy && !(m.leftReady && m.rightReady)
            let cancel=m.linkOnly && (!pad.directBLE || linked || needsAccess || bluetoothOff)
            if searching && (addSide || cancel) {
                HStack(spacing:22) {
                    if addSide {
                        Button(ui("配对另一只")){bluetooth()}
                    }
                    if cancel {
                        Button(ui(linked ? "断开连接":"取消搜索")){model.off()}
                    }
                }.buttonStyle(.plain).font(.caption).foregroundStyle(ice)
            }
        }
    }
}

struct Panel:View {
    @ObservedObject var model:Model
    @AppStorage(DeckLanguage.key) private var language=DeckLanguage.chinese.rawValue
    @State private var page=0
    @State private var detail=0
    @State private var guidePad=Pad.sony
    @State private var fieldTip=false
    @State private var fieldTipShown=false
    private var fieldReady:Bool {
        model.pad.isJoy && m.leftReady && m.rightReady && m.remixing && !m.testing && m.motionIssue.isEmpty &&
            model.options.play.motion && model.options.play.dj && model.options.play.volume>0
    }
    private func showGuide(){guidePad=model.pad;detail=3}
    @State private var hovered:String?
    @State private var pinned:String?
    private var currentHelp:String? {hovered ?? pinned}
    private func dismissHelp(){hovered=nil;pinned=nil}
    private var m:Meter {model.meter}
    private var sony:Bool {model.pad == .sony}
    private var active:Bool {model.effectsActive}
    private var interactive:Bool {model.options.play.interactive && model.options.play.volume>0}
    private var status:String {
        if model.pending {return "启动中"}
        if !m.connected {return sony ? SonyRadio.waiting:m.status}
        if m.testing {return "测试中"}
        if m.mixOffline {return "原声"}
        if m.running && sony && model.options.play.dj && interactive && !m.remixing {return "连接混音中"}
        if !m.performance.isEmpty && (page==2 || m.practice || (m.remixing && !m.performance.hasPrefix("混音中"))) {return m.performance}
        if m.practice {return "试奏中"}
        if model.pad.switchControls {return m.status}
        if !m.input {return "等待音乐"}
        return sony ? m.scene:"已连接"
    }
    private var speaker:Binding<Int> {
        Binding(get:{
            if model.options.play.aftershock {return 1}
            return model.options.stage.speaker ? 2:0
        },set:{ next in
            model.options.stage.speaker=next==2
            model.options.play.aftershock=next==1
        })
    }
    private func name(_ text:String,_ tip:String)->some View {
        let issue = text=="体感" && model.pad.isJoy && model.options.play.motion ? m.motionIssue : ""
        let help = issue.isEmpty ? ui(tip) : ui(issue)+" · "+ui("自动重试中")
        let symbol = issue.isEmpty ? "questionmark.circle":"exclamationmark.circle"
        return HStack(spacing:1) {
            Text(ui(text)).fixedSize()
            Button {
                if pinned==text {dismissHelp()} else {hovered=nil;pinned=text}
            } label:{
                Image(systemName:symbol+(currentHelp==text ? ".fill":""))
                    .font(.system(size:13)).foregroundStyle(!issue.isEmpty ? lilac : currentHelp==text ? ice:Color.white.opacity(0.54))
                    .frame(width:22,height:26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ui(text)+(DeckLanguage.selected.usesEnglish ? " help":"说明"))
            .accessibilityHint(help)
            .background(HelpTracking {inside in
                if inside {
                    if pinned != text {pinned=nil}
                    hovered=text
                } else if hovered==text {hovered=nil}
            })
            .anchorPreference(key:HelpAnchor.self,value:.bounds){[text:HelpAnchor.Hint(bounds:$0,text:help)]}
        }
    }
    private func slider(_ title:String,_ v:Binding<Double>,_ tip:String)->some View {
        HStack(spacing:10){
            name(title,tip).frame(width:DeckLanguage.selected.usesEnglish ? 108:89,alignment:.leading)
            DeckSlider(title:title,value:v)
            Text("\(Int((v.wrappedValue*100).rounded()))%").font(.system(size:12).monospacedDigit())
                .foregroundStyle(.secondary).frame(width:40,alignment:.trailing)
        }.frame(height:30)
    }
    private func effect(_ title:String,_ enabled:Binding<Bool>,_ tip:String,compact:Bool=false)->some View {
        HStack(spacing:compact ? 6:8){
            name(title,tip)
            if !compact {Spacer(minLength:8)}
            Toggle(ui(title),isOn:enabled).toggleStyle(DeckSwitch())
        }.frame(height:30)
    }
    private func choice<C:View>(_ title:String,_ tip:String,@ViewBuilder _ items:()->C)->some View {
        HStack(spacing:10){
            name(title,tip);Spacer(minLength:8)
            items().labelsHidden().fixedSize()
        }.frame(height:30)
    }
    private func icon(_ symbol:String,_ tip:String,_ action:@escaping ()->Void)->some View {
        Button(action:action){Image(systemName:symbol).font(.system(size:15,weight:.medium))
            .frame(width:26,height:26).contentShape(Rectangle())}
            .buttonStyle(.plain).foregroundStyle(.secondary).help(ui(tip)).accessibilityLabel(ui(tip))
    }
    private var historyStrip:some View {
        let keys=m.history.strokes
        return HStack(spacing:4) {
            if keys.isEmpty {
                Image(systemName:"music.note").font(.system(size:11,weight:.medium)).foregroundStyle(ice)
                Text(ui(status)).font(.system(size:12,weight:.regular,design:.rounded))
                    .foregroundStyle(.white.opacity(0.86)).lineLimit(1).minimumScaleFactor(0.8)
            } else {
                ForEach(keys.indices,id:\.self) { i in
                    PadGlyph(key:keys[i],pad:model.pad,latest:i==keys.count-1)
                        .opacity(i==keys.count-1 ? 1:0.64+0.06*Double(i))
                }
            }
            Spacer(minLength:1)
            if !m.history.hint.isEmpty {
                Text(ui(m.history.hint)).foregroundStyle(ice)
            } else if fieldReady && m.fieldCue == .close {
                Text(ui(m.returnSpeed>68 ? "快收 · 重拍":m.returnSpeed<32 ? "缓收 · 回声":"低音回归")).foregroundStyle(ice)
            } else if model.pad.isJoy && !m.gesture.isEmpty {
                Text(ui(m.gesture)).foregroundStyle(ice)
            } else if fieldTip && fieldReady && keys.isEmpty {
                Text(ui("双腕外翻展开声场")).foregroundStyle(ice)
            } else if m.scope.cutoff != 0 {
                Text((m.scope.cutoff>0 ? "HP ":"LP ")+String(Int(abs(m.scope.cutoff)))+" Hz").foregroundStyle(ice)
            } else if m.scope.wet>0.01 {
                Text("FX "+String(Int(m.scope.wet*100))+"%").foregroundStyle(ice)
            } else if !keys.isEmpty && (m.mixOffline || m.practice) {
                Text(ui(m.practice ? "试奏":"原声")).foregroundStyle(.secondary)
            }
        }.font(.system(size:11,weight:.regular,design:.rounded)).monospacedDigit()
         .lineLimit(1).minimumScaleFactor(0.84).frame(height:21)
    }
    private var meter:some View {
        let data=m.scope.points, cut=m.scope.cutoff, phase=m.input ? m.scope.phase:nil
        let showWave=m.connected && m.running && !m.testing
        return VStack(spacing:6) {
            if !m.connected || model.pending {
                HStack(spacing:6) {
                    if sony && !model.pending {
                        Text(ui("按"))
                        Text("PS").font(.system(size:11,weight:.semibold,design:.rounded))
                            .foregroundStyle(ice).frame(width:30,height:20)
                            .background(ice.opacity(0.11),in:RoundedRectangle(cornerRadius:6))
                            .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(ice.opacity(0.24)))
                        Text(ui("键连接"))
                    } else {Text(ui(status)).lineLimit(2).minimumScaleFactor(0.9)}
                    Spacer(minLength:0)
                    if !model.pending && !m.testing && !m.practice {
                        Button(ui("连接指南")){showGuide()}
                            .buttonStyle(.plain).foregroundStyle(ice).font(.system(size:11))
                    }
                }.font(.system(size:12,weight:.regular,design:.rounded)).foregroundStyle(.white.opacity(0.82))
                 .frame(minHeight:24)
            } else {
                historyStrip
                if showWave {
                    Canvas {ctx,size in
                        let w=size.width,h=size.height-9,mid=w/2
                        let peak=data.reduce(Float(0.14)){max($0,$1.hi,-$1.lo)}
                        let spectrum=Gradient(colors:[Color(red:0.41,green:0.78,blue:1),ice,Color(red:0.74,green:0.62,blue:1)])
                        let paint=GraphicsContext.Shading.linearGradient(spectrum,startPoint:.zero,endPoint:CGPoint(x:w,y:0))
                        var bars=Path()
                        // Two peak buckets per bar. Keep the waveform and stereo meters separate.
                        for i in stride(from:0,to:data.count-1,by:2) {
                            let a=data[i],b=data[i+1]
                            let level=CGFloat(max(a.hi,-a.lo,b.hi,-b.lo)/peak)
                            let height=max(1.8,min(h,pow(level,0.77)*h))
                            let x=(CGFloat(i)+1)*w/CGFloat(data.count)
                            bars.addRoundedRect(in:CGRect(x:x-1.06,y:(h-height)/2,width:2.12,height:height),cornerSize:CGSize(width:1.06,height:1.06))
                        }
                        ctx.fill(bars,with:paint)
                        let y=size.height-2
                        func strip(_ lo:CGFloat,_ hi:CGFloat,_ color:Color,_ width:CGFloat=2) {
                            guard abs(hi-lo)>0.01 else{return}
                            let r=CGRect(x:min(lo,hi),y:y-width/2,width:abs(hi-lo),height:width)
                            ctx.fill(Path(roundedRect:r,cornerRadius:width/2),with:.color(color))
                        }
                        let end=phase == nil ? w:w-57
                        let dim=Color.white.opacity(0.12)
                        strip(0,end,dim)
                        if m.fieldCue == .wide && fieldReady {
                            let radius=end*CGFloat(m.spread)/200
                            strip(end/2-radius,end/2+radius,ice,3)
                        } else if cut != 0 {
                            let x=end*CGFloat(max(0,min(1,log10(abs(cut)/20)/3)))
                            strip(x,cut>0 ? end:0,ice)
                        } else {
                            let c=mid-(w-end)/2
                            strip(c-2,c-2-(c-2)*min(1,CGFloat(m.left)*1.7),ice)
                            strip(c+2,c+2+(c-2)*min(1,CGFloat(m.right)*1.7),lilac)
                        }
                        if let phase {
                            strip(w-44,w,dim)
                            let x=w-22+20*CGFloat(phase)
                            strip(x-1.6,x+1.6,phase<0 ? lilac:ice,4)
                        }
                    }.frame(height:50)
                     .help(ui(m.fieldCue == .wide ? "声场":cut==0 ? "下沿显示左右震动。":"下沿显示滤波范围。")+(phase.map{String(format:ui("右侧相位 %+.2f"),$0)} ?? ""))
                     .task(id:fieldReady) {
                        guard fieldReady,!fieldTipShown else{return}
                        fieldTipShown=true;fieldTip=true
                        try? await Task.sleep(nanoseconds:4_000_000_000)
                        fieldTip=false
                    }
                }
            }
        }.padding(.horizontal,12).padding(.vertical,9)
         .background(Color(red:0.065,green:0.071,blue:0.101),
                     in:RoundedRectangle(cornerRadius:8,style:.circular))
    }
    private var header:some View {
        HStack(spacing:10){
            icon("chevron.left","返回"){detail=0}
            Text(detail==3 && DeckLanguage.selected.usesEnglish ? "Connect":ui(detail==3 ? "连接手柄":detail==1 ? "触感微调":"设置")).font(.system(size:15,weight:.semibold))
            Spacer()
            if detail==3 {
                Picker(ui("手柄"),selection:$guidePad){
                    ForEach(Pad.allCases,id: \.self){Text(ui($0.rawValue)).tag($0)}
                }.labelsHidden().fixedSize().pickerStyle(.menu)
            }
        }.frame(height:30)
    }
    private func drumChoice(_ hand:String,_ tone:Binding<JoyTone>)->some View {
        HStack(spacing:7) {
            Text(ui(hand)).foregroundStyle(.secondary).fixedSize()
            Picker(ui(hand),selection:tone) {
                ForEach(JoyTone.allCases,id:\.self) { sound in
                    Text(ui(sound.rawValue)).tag(sound)
                }
            }.labelsHidden().pickerStyle(.menu)
        }.frame(maxWidth:.infinity,alignment:hand=="左手" ? .leading:.trailing)
    }
    private var touch:some View {
        VStack(spacing:8) {
            slider("震动强度",$model.options.intensity,"调整两侧握把的震动力度。")
            if sony {
                effect("自适应扳机",$model.options.stage.triggers,"L2 随低音加重，R2 跟鼓点弹动。")
            }
            if model.pad.switchControls {
                HStack(spacing:0) {
                    effect(model.pad.isJoy ? "DJ":"DJ 互动",$model.options.play.dj,"用摇杆滑音、滤波，肩键切片，ZL / ZR 变调。\n影响所有系统声音，包括通话和通知。",compact:model.pad.isJoy)
                    if model.pad.isJoy {
                        Spacer(minLength:4)
                        effect("体感",$model.options.play.motion,"开启 DJ 后，双腕外翻展开声场。慢收留回声，快收落重拍。",compact:true)
                        Spacer(minLength:4)
                        effect("敲击",Binding(get:{model.options.play.motion && model.options.play.drumsEnabled},
                                           set:{model.options.play.drumsEnabled=$0}),"下挥击鼓，双手齐挥合击。开启 DJ 后，左右交替可切片。",compact:true)
                            .disabled(!model.options.play.motion)
                            .opacity(model.options.play.motion ? 1:0.48)
                    }
                }
            }
            if model.pad.isJoy && model.options.play.motion && model.options.play.drumsEnabled {
                HStack(spacing:20) {
                    drumChoice("左手",$model.options.play.leftTone)
                    drumChoice("右手",$model.options.play.rightTone)
                }.frame(height:30)
            }
            Button{detail=1} label:{
                HStack{Label(ui("触感微调"),systemImage:"slider.horizontal.3");Spacer();Image(systemName:"chevron.right").font(.caption)}
                    .contentShape(Rectangle()).frame(height:28)
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
    }
    private var fine:some View {
        VStack(spacing:8){
            slider("鼓点冲击",$model.options.punch,"增强底鼓起音的冲击感。")
            slider("低音厚度",$model.options.weight,"调整低音尾音的震动力度。")
            slider("清脆度",$model.options.crisp,"增强高频震动和右侧敲击感。")
            slider("节奏密度",$model.options.density,"调高可感受更密的鼓点。")
            slider("空间震动",$model.options.stage.width,"让震动随声音左右移动。")
            slider("低音滑行",$model.options.stage.glide,"低音升降时，震动随之滑动。")
            if sony && model.options.stage.triggers {
                slider("扳机力度",$model.options.stage.force,"调整扳机阻力和弹动力度。")
            }
        }
    }
    private var scene:some View {
        VStack(spacing:8) {
            effect("灯光",$model.options.lightsEnabled,"灯条随重拍闪烁，混音越强越偏玫红。")
            if model.options.lightsEnabled {
                slider("亮度",$model.options.stage.brightness,"调整灯条亮度。")
            }
            choice("扬声器","低音余震为重拍加回响。\n空间声外放所有系统声音，需关闭演奏页的三个开关。"){
                Picker(ui("扬声器"),selection:speaker){
                    Text(ui("关闭")).tag(0);Text(ui("低音余震")).tag(1)
                    Text(ui(model.options.stage.speaker && model.options.play.interactive ? "空间声（暂停）":"空间声")).tag(2).disabled(model.options.play.interactive)
                }
            }
            if speaker.wrappedValue==1 {
                slider("音量",$model.options.play.volume,"调整低音余震和演奏的音量。")
            } else if speaker.wrappedValue==2 && !model.options.play.interactive {
                slider("外放音量",$model.options.stage.volume,"调整手柄外放音量。使用耳机时仍会外放。")
            }
        }
    }
    private var play:some View {
        VStack(spacing:8){
            effect("DJ 互动",$model.options.play.dj,"触摸板滑动搓碟，按下刹车。\n按住 L3 / R3 倾斜，加入混响或回声。\n左杆滑音，右杆扫频，L1 / R1 循环。\n□ 打碟　× 下坠　○ 回声　△ 三连切片\n影响所有系统声音，包括通话和通知。")
            effect("扳机乐器",$model.options.play.keys,"L2 弹贝斯，R2 弹合成音。")
            effect("体感乐器",$model.options.play.motion,"甩腕敲击，动作越快声音越响。")
            if model.options.play.motion {
                choice("音色","选择甩腕时的打击乐音色。"){
                    Picker(ui("音色"),selection:$model.options.play.tone){
                        ForEach(Percussion.allCases,id:\.self){Text(ui($0.rawValue)).tag($0)}
                    }
                }
                slider("灵敏度",$model.options.play.sensitivity,"调高后，轻转手腕即可触发。")
            }
            if model.options.play.interactive {
                slider("演奏音量",$model.options.play.volume,"同步调整演奏音量、混音深度和低音余震。")
            }
        }
    }
    private var settings:some View {
        VStack(spacing:8){
            HStack {
                Text(ui("总开关")).fontWeight(.medium).accessibilityHidden(true)
                Spacer()
                Toggle(ui("总开关"),isOn:$model.effectsActive)
                    .toggleStyle(DeckSwitch())
                    .help(ui(active ? "暂停所有效果":"开启所有效果"))
            }.frame(height:30)
            Divider().padding(.vertical,4)
            HStack(spacing:8) {
                name("触感延后","震动早于声音时调高。每台播放设备单独保存。")
                DeckSlider(title:"触感延后",value:$model.delay,maximum:300,step:5)
                Text("\(Int(model.delay)) ms").monospacedDigit().foregroundStyle(.secondary).frame(width:54,alignment:.trailing)
            }.frame(height:30)
            if sony {
                choice("蓝牙输出","自动优先使用波形，蓝牙拥堵或外放时切换为普通震动。"){
                    Picker(ui("蓝牙输出"),selection:$model.options.output) {
                        Text(ui("自动")).tag(0);Text(ui("波形")).tag(1);Text(ui("普通震动")).tag(2)
                    }
                }
            }
            HStack(spacing:8) {
                name("测试",sony ? "测试握把震动、灯条或扬声器。":"测试手柄震动。").controlSize(.regular)
                Spacer()
                let grip=m.testing && !m.lightTest && !m.speakerTest
                Button(ui(grip ? "停止":"握把")){grip ? model.cancelTest():model.enable(test:true)}
                    .disabled(m.testing && !grip)
                if sony {
                    Button(ui(m.lightTest ? "停止":"灯条")){m.lightTest ? model.cancelTest():model.enable(test:true,lightTest:true)}
                        .disabled(m.testing && !m.lightTest)
                    Button(ui(m.speakerTest ? "停止":"试音")){m.speakerTest ? model.cancelTest():model.enable(test:true,speakerTest:true)}
                        .disabled(!m.speakerTest && (m.testing || model.options.stage.volume==0))
                }
            }.controlSize(.small).frame(height:30).disabled(m.practice)
            if sony && m.connected && interactive {
                let missing=PadInput.names.enumerated().compactMap{m.keyMask & (1 << $0.offset)==0 ? $0.element:nil}
                HStack {
                    name("按键",missing.isEmpty ? "全部按键已响应。":ui("待按下\n")+missing.joined(separator:"  "))
                    Spacer()
                    Text("\(PadInput.names.count-missing.count) / \(PadInput.names.count)").monospacedDigit().foregroundStyle(.secondary)
                }.frame(height:26)
            }
            HStack {
                Text(ui("语言"))
                Spacer()
                Picker(ui("语言"),selection:$language){
                    ForEach(DeckLanguage.allCases,id:\.rawValue){Text($0.title).tag($0.rawValue)}
                }.labelsHidden().fixedSize()
            }.frame(height:28)
            Divider().padding(.vertical,4)
            HStack{
                Button(ui("连接手柄")){showGuide()}.disabled(m.testing || m.practice)
                Spacer()
                Button(ui("退出 HaptiDeck")){NSApp.terminate(nil)}
            }.buttonStyle(.plain).foregroundStyle(.secondary).frame(height:26)
        }
    }
    private var footer:some View {
        let showJam=sony && (m.practice || (page==2 && interactive && !m.running && !m.testing))
        return HStack(spacing:showJam ? 6:8){
            if !showJam {
                Image(systemName:"gamecontroller.fill").foregroundStyle(m.connected ? ice:Color.secondary)
            }
            Picker(ui("手柄"),selection:Binding(get:{model.pad},set:model.choose)){
                ForEach(Pad.allCases,id:\.self){Text(ui($0.rawValue)).tag($0)}
            }.labelsHidden().fixedSize().pickerStyle(.menu)
            .help(ui("选择手柄型号"))
            Spacer(minLength:0)
            Button {showGuide()} label:{
                Text(ui(m.connected ? "已连接":m.linkOnly ? "搜索中":"连接"))
                    .lineLimit(1).minimumScaleFactor(0.84)
            }.buttonStyle(.plain).foregroundStyle(ice).help(ui("连接手柄")).disabled(m.testing || m.practice)
            if showJam {
                Button(ui(m.practice ? "结束试奏":"自由试奏")){
                    m.practice ? model.off():model.enable(practice:true)
                }.controlSize(.small).fixedSize().help(ui("单独演奏手柄乐器。"))
            }
            Divider().frame(height:14).padding(.leading,4)
            Button {detail=2} label:{
                Image(systemName:"gearshape").font(.system(size:15,weight:.medium))
                    .foregroundStyle(.white.opacity(0.77)).frame(width:26,height:28).contentShape(Rectangle())
            }.buttonStyle(.plain).help(ui("设置")).accessibilityLabel(ui("设置"))
        }.frame(height:28)
    }
    private var controls:some View {
        VStack(spacing:14){
            if detail==0 {
                if active {meter} else {
                    HStack(spacing:6) {
                        Image(systemName:"pause.circle").accessibilityHidden(true)
                        Text(ui("已暂停"))
                        Spacer()
                    }.font(.system(size:12)).foregroundStyle(.secondary).frame(height:24)
                }
                if sony {
                    HStack(spacing:3) {
                        ForEach(["触感","声光","演奏"].indices,id:\.self){index in
                            let title=["触感","声光","演奏"][index]
                            Button{page=index} label:{
                                Text(ui(title)).font(.system(size:13,weight:page==index ? .semibold:.regular))
                                    .foregroundStyle(page==index ? ice:Color.white.opacity(0.68))
                                    .frame(maxWidth:.infinity).frame(height:26)
                                    .background(page==index ? ice.opacity(0.15):Color.clear,in:RoundedRectangle(cornerRadius:7))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                             .accessibilityAddTraits(page==index ? .isSelected:[])
                        }
                    }.padding(3).background(Color.black.opacity(0.23),in:RoundedRectangle(cornerRadius:10))
                }
                if page==2 && sony {play}
                else if page==1 && sony {scene}
                else {touch}
            } else if detail==1 {fine}
            else if detail==3 {ConnectionPage(model:model,pad:guidePad){detail=0}}
            else {settings}
            if let error=m.error,detail != 3 || model.pad==guidePad {
                Text(ui(error)).font(.caption).foregroundStyle(lilac).fixedSize(horizontal:false,vertical:true)
            } else if detail != 3 && active && m.mixOffline {
                HStack {
                    Text(ui(m.status)).font(.caption).foregroundStyle(lilac)
                    Spacer()
                    Button(ui("重试混音")){model.retryMix()}.controlSize(.small)
                }
            } else if detail != 3 && active && (detail != 0 || m.status != status) && (m.status.contains("拥堵") || m.status.contains("失败") || m.status.contains("中断")) {
                Text(ui(m.status)).font(.caption).foregroundStyle(lilac).fixedSize(horizontal:false,vertical:true)
            } else if detail != 0 && detail != 3 && active && !m.connected {
                Text(ui(status)).font(.caption).foregroundStyle(lilac)
            }
            if detail==0 {Divider();footer}
        }
    }
    var body:some View {
        VStack(spacing:0) {
            if detail != 0 {header.padding(.top,13).padding(.bottom,10)}
            controls.padding(.top,detail==0 ? 16:0)
        }
        .padding(.horizontal,18).padding(.bottom,16).frame(width:348).font(.system(size:13,weight:.regular,design:.rounded)).tint(ice).preferredColorScheme(.dark)
        .background(graphite)
        .environment(\.locale,Locale(identifier:DeckLanguage.selected.usesEnglish ? "en":"zh-Hans"))
        .onChange(of:language){dismissHelp()}
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("HaptiDeck.page"))){ note in
            if let target=note.object as? Int {if target==3 {showGuide()} else {detail=target}}
        }
        .focusEffectDisabled()
        .overlayPreferenceValue(HelpAnchor.self){positions in
            if let key=currentHelp,let hint=positions[key] {
                GeometryReader { proxy in
                    let rect=proxy[hint.bounds]
                    let below=rect.midY<proxy.size.height/2
                    Text(hint.text)
                        .font(.system(size:12)).lineSpacing(3).foregroundStyle(Color.white)
                        .fixedSize(horizontal:false,vertical:true)
                        .padding(.horizontal,12).padding(.vertical,10)
                        .background(Color(red:0.155,green:0.165,blue:0.212),in:RoundedRectangle(cornerRadius:10))
                        .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.white.opacity(0.14)))
                        .shadow(color:.black.opacity(0.38),radius:8,y:3)
                        .contentShape(Rectangle()).onTapGesture{dismissHelp()}
                        .frame(width:proxy.size.width-36,height:below ? proxy.size.height-rect.maxY : rect.minY,
                               alignment:below ? .topLeading:.bottomLeading)
                        .offset(x:18,y:below ? rect.maxY+4 : -4)
                }
            }
        }
        .onDisappear{dismissHelp()}
        .onChange(of:active){dismissHelp()}
        .onChange(of:page){dismissHelp()}
        .onChange(of:detail){dismissHelp()}
        .onChange(of:model.pad){dismissHelp();page=0;if detail != 3 {detail=0}}
        .onChange(of:model.options){
            dismissHelp();model.save()
            if m.practice && !interactive {model.off()}
        }
        .onChange(of:model.delay){dismissHelp();model.save()}
    }
}

// Capture the menu bar once per opening. A resize must never choose a new display.
struct MenuAnchor {
    let visible:NSRect
    let center,top:CGFloat

    init?(button:NSRect,screen:NSRect,visible:NSRect,click:NSPoint?=nil,barHeight:CGFloat=24) {
        let band=max(barHeight,screen.maxY-visible.maxY)
        func inBar(_ p:NSPoint)->Bool {
            screen.contains(p) && p.y>=screen.maxY-band-2
        }
        let valid = !button.isEmpty && inBar(NSPoint(x:button.midX,y:button.midY))
        if let click {
            guard inBar(click) else{return nil}
            center = valid && abs(button.midX-click.x)<=max(button.width/2,barHeight*0.7) ? button.midX:click.x
        } else {
            guard valid else{return nil}
            center=button.midX
        }
        self.visible=visible
        top=min(visible.maxY,screen.maxY-barHeight,valid ? button.minY:screen.maxY)-5
    }
    func frame(_ size:NSSize)->NSRect {
        let safe=visible.insetBy(dx:6,dy:0)
        let x=max(safe.minX,min((center-size.width/2).rounded(),safe.maxX-size.width))
        return NSRect(x:x,y:max(safe.minY,top-size.height),width:size.width,height:size.height)
    }
}

final class DeckPanel:NSPanel {
    // Leave the input method and its composition window with the editor.
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    private var anchor:MenuAnchor?
    private var outside:Any?
    private var measured=NSSize.zero

    init(content:Panel) {
        super.init(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isReleasedWhenClosed=false
        level = .popUpMenu
        collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary,.transient,.ignoresCycle]
        hidesOnDeactivate=false
        becomesKeyOnlyIfNeeded=true
        isMovable=false
        animationBehavior = .none
        isOpaque=false
        backgroundColor = .clear
        hasShadow=true
        appearance=NSAppearance(named:.darkAqua)
        acceptsMouseMovedEvents=true
        let host=NSHostingView(rootView:content.fixedSize().onGeometryChange(for:CGSize.self) { $0.size } action: { [weak self] size in
            self?.resize(to:size)
        })
        host.wantsLayer=true
        host.layer?.cornerRadius=14
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds=true
        host.layer?.backgroundColor=NSColor(graphite).cgColor
        host.sizingOptions=[.intrinsicContentSize]
        contentView=host
    }

    private func resize(to size:NSSize) {
        guard size.width>0,size.height>0 else{return}
        measured=NSSize(width:ceil(size.width),height:ceil(size.height))
        guard let anchor else{return}
        let target=anchor.frame(measured)
        if frame != target {setFrame(target,display:true,animate:false);invalidateShadow()}
    }

    func position(at position:MenuAnchor) {
        anchor=position
        let size=contentView!.fittingSize
        resize(to:size.width>0 && size.height>0 ? size:measured)
    }

    func present(at position:MenuAnchor) {
        self.position(at:position)
        guard measured != .zero else{return}
        orderFrontRegardless()
        if outside==nil {
            outside=NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
                self?.dismiss()
            }
        }
    }

    @objc func dismiss(_ notification:Notification?=nil) {
        if let outside {NSEvent.removeMonitor(outside);self.outside=nil}
        anchor=nil
        orderOut(nil)
    }
}

enum MenuGlyph {
    enum State:Int,CaseIterable {case paused,waiting,playing}
    // 48-unit, y-up artwork shared by the menu, app tiles and end card.
    static let bars:[(CGFloat,CGFloat,CGFloat)]=[(-21,0,11),(-14,1,27),(-7,0,17),(7,0,17),(14,-1,27),(21,0,11)]
    static let radius:CGFloat=2.35
    static let ice=NSColor(srgbRed:169/255,green:199/255,blue:1,alpha:1)
    static let navy=NSColor(srgbRed:25/255,green:42/255,blue:81/255,alpha:1)
    static func draw(_ state:State,in rect:NSRect,light:Bool=false,menu:Bool=false) {
        let scale=rect.width/48
        let shape=NSBezierPath()
        func bar(_ x:CGFloat,_ y:CGFloat,_ height:CGFloat) {
            let b=NSRect(x:rect.midX+(x-radius)*scale,y:rect.midY+(y-height/2)*scale,
                         width:2*radius*scale,height:height*scale)
            shape.appendRoundedRect(b,xRadius:radius*scale,yRadius:radius*scale)
        }
        for (x,y,h) in bars {bar(x,state == .paused ? 0:y,state == .paused ? 9:h)}
        if state == .waiting {
            // A gap through the bars signals that the controller is offline.
            let mask=NSBezierPath(rect:rect)
            mask.appendRect(NSRect(x:rect.minX,y:rect.midY-0.75,width:rect.width,height:1.5))
            mask.windingRule = .evenOdd
            NSGraphicsContext.saveGraphicsState()
            mask.addClip()
        } else {bar(0,0,2*radius)}
        if menu {
            (light ? NSColor.white:NSColor.black).withAlphaComponent(0.65).setStroke()
            shape.lineWidth=0.65;shape.stroke()
        }
        let color=state == .paused ? (light ? NSColor.black:NSColor.white):(light ? navy:ice)
        color.setFill();shape.fill()
        if state == .waiting {NSGraphicsContext.restoreGraphicsState()}
    }
    static func image(_ state:State,light:Bool=false)->NSImage {
        let image=NSImage(size:NSSize(width:22,height:18),flipped:false){rect in
            draw(state,in:rect,light:light,menu:true)
            return true
        }
        image.isTemplate=false
        image.accessibilityDescription="HaptiDeck"
        return image
    }
}


final class Delegate:NSObject,NSApplicationDelegate {
    let model=Model()
    private lazy var panel=DeckPanel(content:Panel(model:model))
    private var pendingShow:DispatchWorkItem?
    private var item:NSStatusItem!
    private var glyph=MenuGlyph.State.paused
    private var appearanceObserver:NSKeyValueObservation?
    private func refreshIcon(){
        guard let button=item.button else{return}
        let light=button.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .aqua
        button.image=MenuGlyph.image(glyph,light:light)
    }
    #if DEBUG
    private var diagnosticTick=0.0
    #endif
    func applicationDidFinishLaunching(_ notification:Notification){
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        appearanceObserver=item.button?.observe(\.effectiveAppearance,options:[.initial,.new]) { [weak self] _,_ in
            self?.refreshIcon()
        }
        item.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        item.button?.target=self; item.button?.action=#selector(toggle)
        NotificationCenter.default.addObserver(panel,selector:#selector(DeckPanel.dismiss),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        for name in [NSWorkspace.activeSpaceDidChangeNotification,NSWorkspace.didActivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(panel,selector:#selector(DeckPanel.dismiss),name:name,object:nil)
        }
        model.icon={ [weak self] active in
            let button=self?.item.button
            let waiting=active && self?.model.meter.connected==false
            let state:MenuGlyph.State=waiting ? .waiting:active ? .playing:.paused
            if self?.glyph != state {self?.glyph=state;self?.refreshIcon()}
            button?.toolTip=waiting ? ui(self?.model.pad == .sony ? "DualSense 已断开，按 PS 键连接":(self?.model.meter.status ?? "等待连接")):"HaptiDeck"
            #if DEBUG
            if let self, CommandLine.arguments.contains("--diagnostics"),ProcessInfo.processInfo.systemUptime-self.diagnosticTick>0.9 {
                self.diagnosticTick=ProcessInfo.processInfo.systemUptime
                let m=self.model.meter
                let line="time=\(Int(Date().timeIntervalSince1970)) running=\(m.running) connected=\(m.connected) input=\(m.input) output=\(max(m.left,m.right)>0.001) mix=\(m.remixing) mixFailures=\(m.mixFailures) retrying=\(m.retrying) frames=\(m.mixFrames) signal=\(m.signalFrames) changed=\(m.modified) connections=\(m.connections) writes=\(m.writes) failures=\(m.writeErrors) lastError=\(m.lastWriteError) reports=\(m.reports) imu=\(m.imuL),\(m.imuR) drums=\(m.hitsL),\(m.hitsR) opens=\(m.opens) closes=\(m.closes) returnSpeed=\(m.returnSpeed) spread=\(m.spread) keys=\(m.keyMask.nonzeroBitCount) walls=\(m.walls) thumps=\(m.thumps) scrubTicks=\(m.swipes) reverbTicks=\(m.room) echoTicks=\(m.echo) status=\(m.status) error=\(m.error ?? "-")"
                try? line.write(to:FileManager.default.temporaryDirectory.appendingPathComponent("undertone-state.txt"),atomically:true,encoding:.utf8)
            }
            #endif
        }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(sleep),name:NSWorkspace.willSleepNotification,object:nil)
        DispatchQueue.main.async {
            if !CommandLine.arguments.contains("--background") {self.show()}
            if !CommandLine.arguments.contains("--paused") {self.model.enable()}
        }
    }
    @objc func sleep(){panel.dismiss();model.off()}
    private func contextMenu()->NSMenu {
        let menu=NSMenu()
        menu.autoenablesItems=false
        @discardableResult func add(_ title:String,_ action:Selector?,_ symbol:String,_ key:String="")->NSMenuItem {
            let row=menu.addItem(withTitle:title,action:action,keyEquivalent:key)
            row.target=self
            row.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            return row
        }
        let m=model.meter
        let on=model.effectsActive
        add(ui(on ? "暂停所有效果":"开启所有效果"),#selector(toggleMusic),on ? "pause.circle":"play.circle")
        menu.addItem(.separator())
        add(ui("连接手柄"),#selector(openGuide),"gamecontroller").isEnabled = !m.testing && !m.practice && !model.pending
        add(ui("设置"),#selector(openSettings),"gearshape",",")
        let row=add(ui("语言"),nil,"globe")
        let languages=NSMenu()
        for lang in DeckLanguage.allCases {
            let option=languages.addItem(withTitle:lang.title,action:#selector(languageChanged(_:)),keyEquivalent:"")
            option.target=self
            option.representedObject=lang.rawValue
            option.state=lang == DeckLanguage.selected ? .on:.off
        }
        row.submenu=languages
        menu.addItem(.separator())
        add(ui("退出 HaptiDeck"),#selector(quitApp),"power","q")
        return menu
    }
    @objc private func languageChanged(_ sender:NSMenuItem){
        guard let code=sender.representedObject as? String,let value=DeckLanguage(rawValue:code) else{return}
        DeckLanguage.selected=value
        model.icon?(model.meter.running || model.meter.practice || model.meter.testing)
    }
    @objc private func quitApp(){NSApp.terminate(nil)}
    @objc private func toggleMusic(){
        model.effectsActive.toggle()
    }
    @objc private func openSettings(){present(2)}
    @objc private func openGuide(){present(3)}
    private var menuClick:NSPoint?
    private func present(_ page:Int){
        let location=menuClick
        DispatchQueue.main.async { [weak self] in self?.show(click:location,page:page) }
    }
    @objc func toggle(){
        pendingShow?.cancel()
        let event=NSApp.currentEvent
        let click=event.flatMap { e in
            [.leftMouseUp,.rightMouseUp].contains(e.type) ? NSEvent.mouseLocation:nil
        }
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control)==true {
            guard let button=item.button else{return}
            panel.dismiss()
            menuClick=click
            let menu=contextMenu()
            menu.popUp(positioning:nil,at:NSPoint(x:0,y:button.isFlipped ? button.bounds.maxY:button.bounds.minY),in:button)
        } else {
            panel.isVisible ? panel.dismiss():show(click:click)
        }
    }
    private func locate(_ button:NSStatusBarButton,click:NSPoint?)->MenuAnchor? {
        guard let window=button.window else{return nil}
        var rect=window.convertToScreen(button.convert(button.bounds,to:nil))
        // The menu bar host can park its proxy above the sole display while
        // keeping the correct X. Never project this across multiple displays.
        if NSScreen.screens.count==1,let screen=NSScreen.screens.first,
           rect.minY>=screen.frame.maxY,rect.minY-screen.frame.maxY<=3*NSStatusBar.system.thickness {
            rect.origin.y=screen.frame.maxY-max(rect.height,NSStatusBar.system.thickness)
        }
        for screen in NSScreen.screens {
            if let anchor=MenuAnchor(button:rect,screen:screen.frame,visible:screen.visibleFrame,
                                     click:click,barHeight:NSStatusBar.system.thickness) {return anchor}
        }
        return nil
    }
    private func show(click:NSPoint?=nil,page:Int?=nil,attempt:Int=0){
        guard let button=item.button else{return}
        if attempt==0 {pendingShow?.cancel()}
        // AppKit can report an off-screen status item on launch. Never flash a
        // guessed position while waiting for the menu bar to finish layout.
        guard let anchor=locate(button,click:click) else{
            guard attempt<8 else{return}
            let retry=DispatchWorkItem { [weak self] in self?.show(page:page,attempt:attempt+1) }
            pendingShow=retry
            DispatchQueue.main.asyncAfter(deadline:.now()+0.08,execute:retry)
            return
        }
        pendingShow=nil
        model.route=try? Route.current();model.loadDelay()
        if let page {NotificationCenter.default.post(name:Notification.Name("HaptiDeck.page"),object:page)}
        panel.present(at:anchor)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool{show();return true}
    func applicationWillTerminate(_ notification:Notification){panel.dismiss();model.quit()}
}
@main struct App {
    static func main(){
        let app=NSApplication.shared
        let delegate=Delegate()
        app.setActivationPolicy(.accessory)
        app.delegate=delegate
        withExtendedLifetime(delegate){app.run()}
    }
}
