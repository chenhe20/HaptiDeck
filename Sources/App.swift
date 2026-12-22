import AppKit
import SwiftUI

let mint = Color(red:0.72,green:0.96,blue:0.75)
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
    func enable(test:Bool=false,lightTest:Bool=false,speakerTest:Bool=false,practice:Bool=false){
        pending=true;route=try? Route.current();loadDelay()
        engine.start(pad,test:test,lightTest:lightTest,speakerTest:speakerTest,practice:practice)
    }
    func retryMix(){engine.retryMix()}
    func off(){engine.stop()}
    func cancelTest(){engine.cancelTest()}
    func quit(){engine.terminate()}
}
// A menu-bar popover can be non-key. The system switch and slider then draw
// their "on" color as graphite even though editing is still possible.
private struct MintSwitch:ToggleStyle {
    var large=false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration:Configuration)->some View {
        let height:CGFloat=large ? 24:20
        let width:CGFloat=large ? 44:36
        return Button {configuration.isOn.toggle()} label:{
            Capsule().fill(configuration.isOn ? mint:Color.white.opacity(0.24))
                .frame(width:width,height:height)
                .overlay(alignment:configuration.isOn ? .trailing:.leading){
                    Circle().fill(configuration.isOn ? Color(red:0.1,green:0.19,blue:0.15):Color.white)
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
private final class MintSliderCell:NSSliderCell {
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
        NSColor(mint).setFill()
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
private struct MintSlider:NSViewRepresentable {
    let title:String
    @Binding var value:Double
    var maximum:Double=1
    var step:Double=0
    final class Coordinator:NSObject {
        var slider:MintSlider
        init(_ slider:MintSlider){self.slider=slider}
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
        view.cell=MintSliderCell()
        view.controlSize = .small
        view.target=context.coordinator
        view.action=#selector(Coordinator.change)
        view.isContinuous=true
        view.setContentHuggingPriority(.defaultLow,for:.horizontal)
        return view
    }
    func updateNSView(_ view:NSSlider,context:Context){
        context.coordinator.slider=self
        view.setAccessibilityLabel(title)
        if view.maxValue != maximum {view.maxValue=maximum}
        if view.doubleValue != value {view.doubleValue=value}
    }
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
struct Panel:View {
    @ObservedObject var model:Model
    @State private var page=0
    @State private var detail=0
    @State private var hovered:String?
    @State private var pinned:String?
    private var currentHelp:String? {hovered ?? pinned}
    private func dismissHelp(){hovered=nil;pinned=nil}
    private var m:Meter {model.meter}
    private var sony:Bool {model.pad == .sony}
    private var active:Bool {m.running || m.practice || m.testing || model.pending}
    private var interactive:Bool {model.options.play.interactive && model.options.play.volume>0}
    private var status:String {
        if model.pending {return "启动中"}
        if !m.connected {return sony ? SonyRadio.waiting:m.status}
        if m.testing {return "测试中"}
        if m.mixOffline {return "原声"}
        if m.running && sony && model.options.play.dj && interactive && !m.remixing {return "连接混音中"}
        if !m.performance.isEmpty && (page==2 || m.practice || (m.remixing && !m.performance.hasPrefix("混音中"))) {return m.performance}
        if m.practice {return "试奏中"}
        if model.pad.originalSwitch {return m.status}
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
        HStack(spacing:1) {
            Text(text).fixedSize()
            Button {
                if pinned==text {dismissHelp()} else {hovered=nil;pinned=text}
            } label:{
                Image(systemName:currentHelp==text ? "questionmark.circle.fill":"questionmark.circle")
                    .font(.system(size:13)).foregroundStyle(currentHelp==text ? mint:Color.white.opacity(0.54))
                    .frame(width:22,height:26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text+"说明")
            .accessibilityHint(tip)
            .onHover{inside in
                if inside {
                    if pinned != text {pinned=nil}
                    hovered=text
                } else if hovered==text {hovered=nil}
            }
            .anchorPreference(key:HelpAnchor.self,value:.bounds){[text:HelpAnchor.Hint(bounds:$0,text:tip)]}
        }
    }
    private func slider(_ title:String,_ v:Binding<Double>,_ tip:String)->some View {
        HStack(spacing:10){
            name(title,tip).frame(width:89,alignment:.leading)
            MintSlider(title:title,value:v)
            Text("\(Int((v.wrappedValue*100).rounded()))%").font(.system(size:12).monospacedDigit())
                .foregroundStyle(.secondary).frame(width:40,alignment:.trailing)
        }.frame(height:30)
    }
    private func effect(_ title:String,_ enabled:Binding<Bool>,_ tip:String)->some View {
        HStack(spacing:8){
            name(title,tip);Spacer(minLength:8)
            Toggle(title,isOn:enabled).toggleStyle(MintSwitch())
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
            .buttonStyle(.plain).foregroundStyle(.secondary).help(tip).accessibilityLabel(tip)
    }
    private var meter:some View {
        let scope=m.scope
        let cut=scope.cutoff
        let tint=Color(red:0.57,green:0.90,blue:1)
        let diode=Color(red:Double(m.rgb[0])/255,green:Double(m.rgb[1])/255,blue:Double(m.rgb[2])/255)
        let label=scope.phase.map{String(format:"%+.2f",$0)} ?? "—"
        return VStack(spacing:5){
            HStack(spacing:6){
                Circle().fill(m.rgb == [0,0,0] ? .white.opacity(0.26):diode)
                    .frame(width:7,height:7).shadow(color:diode,radius:4)
                Text(status).font(.system(size:11,weight:.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength:0)
                if cut != 0 {
                    Text((cut>0 ? "HP ":"LP ")+String(Int(abs(cut)))+" Hz").foregroundStyle(tint)
                } else if scope.wet>0.01 {
                    Text("FX "+String(Int(scope.wet*100))+"%").foregroundStyle(tint)
                }
                Text("φ "+label).frame(width:57,alignment:.trailing)
                    .foregroundStyle((scope.phase ?? 0) < -0.2 ? Color.orange:mint)
                    .help("左右声道相关度。+1 同相，0 不相关，−1 反相。")
            }.font(.system(size:10,weight:.medium,design:.monospaced)).lineLimit(1)
            Canvas {ctx,size in
                let w=size.width-69,h=size.height-8
                let center=CGPoint(x:size.width-28,y:h/2)
                let grid=Color.white.opacity(0.10)
                func line(_ a:CGPoint,_ b:CGPoint,_ c:Color,_ width:CGFloat=0.65){
                    var path=Path();path.move(to:a);path.addLine(to:b)
                    ctx.stroke(path,with:.color(c),lineWidth:width)
                }
                for i in 0...8 {
                    let x=CGFloat(i)*w/8
                    line(CGPoint(x:x,y:2),CGPoint(x:x,y:h-2),grid)
                }
                for i in 1...3 {
                    let y=CGFloat(i)*h/4
                    line(CGPoint(x:0,y:y),CGPoint(x:w,y:y),grid)
                }
                let palette=Gradient(colors:[mint,tint,Color(red:0.68,green:0.62,blue:1)])
                let paint=GraphicsContext.Shading.linearGradient(palette,startPoint:.zero,endPoint:CGPoint(x:w,y:0))
                let data=scope.points
                var top=Path(),bottom=Path(),body=Path()
                let peak=data.reduce(Float(0.15)){max($0,$1.hi,-$1.lo)}
                func point(_ i:Int,_ value:Float)->CGPoint {
                    let x=CGFloat(i)*w/CGFloat(data.count-1)
                    let v=CGFloat(value/peak)
                    return CGPoint(x:x,y:h*(0.5-0.47*v))
                }
                for i in data.indices {
                    let a=point(i,data[i].hi),b=point(i,data[i].lo)
                    if i==0 {top.move(to:a);body.move(to:a);bottom.move(to:b)}
                    else {top.addLine(to:a);body.addLine(to:a);bottom.addLine(to:b)}
                }
                for i in data.indices.reversed(){body.addLine(to:point(i,data[i].lo))}
                body.closeSubpath()
                ctx.opacity=0.23;ctx.fill(body,with:paint)
                ctx.opacity=0.96;ctx.stroke(top,with:paint,lineWidth:1)
                ctx.opacity=0.78;ctx.stroke(bottom,with:paint,lineWidth:0.85)
                ctx.opacity=1
                line(CGPoint(x:w+7,y:0),CGPoint(x:w+7,y:h),grid)
                // A stereo vectorscope. The vertical axis is mid, horizontal is side.
                let radius=h*0.47
                for frac:CGFloat in [0.5,1]{
                    let r=radius*frac
                    ctx.stroke(Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r,width:r*2,height:r*2)),with:.color(grid),lineWidth:0.7)
                }
                for i in 0...3 {
                    let angle=CGFloat(i) * .pi/4
                    let x=radius*cos(angle),y=radius*sin(angle)
                    line(CGPoint(x:center.x-x,y:center.y-y),CGPoint(x:center.x+x,y:center.y+y),grid)
                }
                let phaseColor=(scope.phase ?? 0)<0 ? Color.orange:mint
                var trace=Path()
                for (i,p) in data.suffix(48).enumerated(){
                    let x=CGFloat((p.l-p.r)/peak),y=CGFloat((p.l+p.r)/peak)
                    let scale=radius/max(1.05,sqrt(x*x+y*y))
                    let a=CGPoint(x:center.x+x*scale,y:center.y-y*scale)
                    if i==0 {trace.move(to:a)} else {trace.addLine(to:a)}
                    ctx.fill(Path(ellipseIn:CGRect(x:a.x-0.85,y:a.y-0.85,width:1.7,height:1.7)),with:.color(phaseColor.opacity(0.7)))
                }
                ctx.stroke(trace,with:.color(phaseColor.opacity(0.48)),lineWidth:0.65)
                // Separate log-frequency strip, so the time axis stays unambiguous.
                let y=size.height-2
                line(CGPoint(x:0,y:y),CGPoint(x:w,y:y),grid,2)
                if cut != 0 {
                    let x=w*CGFloat(max(0,min(1,log10(abs(cut)/20)/3)))
                    let end=cut>0 ? w:0
                    line(CGPoint(x:x,y:y),CGPoint(x:end,y:y),tint,2)
                    line(CGPoint(x:x,y:y-4),CGPoint(x:x,y:y+2),.white,1.5)
                } else {
                    let mid=w/2
                    line(CGPoint(x:mid-1,y:y),CGPoint(x:mid-1-(mid-1)*min(1,CGFloat(m.left)*1.7),y:y),mint,2)
                    line(CGPoint(x:mid+1,y:y),CGPoint(x:mid+1+(mid-1)*min(1,CGFloat(m.right)*1.7),y:y),tint,2)
                }
                line(CGPoint(x:center.x-radius,y:y),CGPoint(x:center.x+radius,y:y),grid,2)
                if let corr=scope.phase {
                    let marker=center.x+radius*CGFloat(corr)
                    line(CGPoint(x:marker,y:y-2),CGPoint(x:marker,y:y+1.8),phaseColor,2)
                }
            }.frame(height:58)
            .help("左侧为波形，底边为震动强度或滤波范围。右侧竖向为同相，横向为反相。")
        }.padding(.horizontal,12).padding(.vertical,9)
         .background(Color(red:0.075,green:0.083,blue:0.108),in:RoundedRectangle(cornerRadius:12))
         .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(.white.opacity(0.065)))
    }
    private var header:some View {
        HStack(spacing:10){
            if detail==0 {
                Image(systemName:"waveform").font(.system(size:18,weight:.semibold)).foregroundStyle(mint)
                Text("Undertone").font(.system(size:17,weight:.semibold))
            } else {
                icon("chevron.left","返回"){detail=0}
                Text(detail==1 ? "触感微调":"设置").font(.system(size:15,weight:.semibold))
            }
            Spacer()
            if detail==0 {icon("gearshape","设置"){detail=2}}
            Toggle("音乐触感",isOn:Binding(get:{active},set:{v in v ? model.enable():model.off()}))
                .toggleStyle(MintSwitch(large:true))
                .help(active ? "停止所有效果":"跟随系统音乐")
        }.frame(height:30)
    }
    private var touch:some View {
        VStack(spacing:8) {
            slider("震动强度",$model.options.intensity,"调整两侧握把的震动力度。")
            if sony {
                effect("自适应扳机",$model.options.stage.triggers,"L2 随低音加重，R2 跟鼓点弹动。")
            }
            if model.pad.originalSwitch {
                effect("DJ 互动",$model.options.play.dj,"用摇杆滑音、滤波，肩键切片，ZL / ZR 变调。\n影响所有系统声音，包括通话和通知。")
            }
            Button{detail=1} label:{
                HStack{Label("触感微调",systemImage:"slider.horizontal.3");Spacer();Image(systemName:"chevron.right").font(.caption)}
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
                Picker("扬声器",selection:speaker){
                    Text("关闭").tag(0);Text("低音余震").tag(1)
                    Text(model.options.stage.speaker && model.options.play.interactive ? "空间声（暂停）":"空间声").tag(2).disabled(model.options.play.interactive)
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
                    Picker("音色",selection:$model.options.play.tone){
                        ForEach(Percussion.allCases,id:\.self){Text($0.rawValue).tag($0)}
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
            HStack(spacing:8) {
                name("触感延后","震动早于声音时调高。每台播放设备单独保存。")
                MintSlider(title:"触感延后",value:$model.delay,maximum:300,step:5)
                Text("\(Int(model.delay)) ms").monospacedDigit().foregroundStyle(.secondary).frame(width:54,alignment:.trailing)
            }.frame(height:30)
            if sony {
                choice("蓝牙输出","自动优先使用波形，蓝牙拥堵或外放时切换为普通震动。"){
                    Picker("蓝牙输出",selection:$model.options.output) {
                        Text("自动").tag(0);Text("波形").tag(1);Text("普通震动").tag(2)
                    }
                }
            }
            HStack(spacing:8) {
                name("测试",sony ? "测试握把震动、灯条或扬声器。":"测试手柄震动。").controlSize(.regular)
                Spacer()
                let grip=m.testing && !m.lightTest && !m.speakerTest
                Button(grip ? "停止":"握把"){grip ? model.cancelTest():model.enable(test:true)}
                    .disabled(m.testing && !grip)
                if sony {
                    Button(m.lightTest ? "停止":"灯条"){m.lightTest ? model.cancelTest():model.enable(test:true,lightTest:true)}
                        .disabled(m.testing && !m.lightTest)
                    Button(m.speakerTest ? "停止":"试音"){m.speakerTest ? model.cancelTest():model.enable(test:true,speakerTest:true)}
                        .disabled(!m.speakerTest && (m.testing || model.options.stage.volume==0))
                }
            }.controlSize(.small).frame(height:30).disabled(m.practice)
            if sony && m.connected && interactive {
                let missing=PadInput.names.enumerated().compactMap{m.keyMask & (1 << $0.offset)==0 ? $0.element:nil}
                HStack {
                    name("按键",missing.isEmpty ? "全部按键已响应。":"待按下\n"+missing.joined(separator:"  "))
                    Spacer()
                    Text("\(PadInput.names.count-missing.count) / \(PadInput.names.count)").monospacedDigit().foregroundStyle(.secondary)
                }.frame(height:26)
            }
            Divider().padding(.vertical,4)
            HStack{
                Button("蓝牙设置"){NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.BluetoothSettings")!)}
                Spacer()
                Button("退出 Undertone"){NSApp.terminate(nil)}
            }.buttonStyle(.plain).foregroundStyle(.secondary).frame(height:26)
        }
    }
    private var footer:some View {
        HStack(spacing:8){
            Image(systemName:"gamecontroller.fill").foregroundStyle(m.connected ? mint:Color.secondary)
            Picker("手柄",selection:Binding(get:{model.pad},set:model.choose)){
                ForEach(Pad.allCases,id:\.self){Text($0.rawValue).tag($0)}
            }.labelsHidden().fixedSize().pickerStyle(.menu)
            .help(model.pad == .joy ? "在系统蓝牙设置中分别配对左右 Joy-Con。":model.pad != .pro ? "通过系统蓝牙连接 \(model.pad.rawValue)。":"开启后长按顶部 SYNC，建立临时连接。")
            Spacer()
            if sony && (m.practice || (page==2 && interactive && !m.running && !m.testing)) {
                Button(m.practice ? "结束试奏":"自由试奏"){
                    m.practice ? model.off():model.enable(practice:true)
                }.help("单独演奏手柄乐器。")
            }
        }.frame(height:28)
    }
    var body:some View {
        VStack(spacing:14){
            header
            if detail==0 {
                if active {meter}
                if sony {
                    HStack(spacing:3) {
                        ForEach(["触感","声光","演奏"].indices,id:\.self){index in
                            let title=["触感","声光","演奏"][index]
                            Button{page=index} label:{
                                Text(title).font(.system(size:13,weight:page==index ? .semibold:.regular))
                                    .foregroundStyle(page==index ? mint:Color.white.opacity(0.68))
                                    .frame(maxWidth:.infinity).frame(height:26)
                                    .background(page==index ? mint.opacity(0.11):Color.clear,in:RoundedRectangle(cornerRadius:7))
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
            else {settings}
            if let error=m.error {
                Text(error).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            } else if active && m.mixOffline {
                HStack {
                    Text(m.status).font(.caption).foregroundStyle(.orange)
                    Spacer()
                    Button("重试混音"){model.retryMix()}.controlSize(.small)
                }
            } else if active && (detail != 0 || m.status != status) && (m.status.contains("拥堵") || m.status.contains("失败") || m.status.contains("中断")) {
                Text(m.status).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            } else if detail != 0 && active && !m.connected {
                Text(status).font(.caption).foregroundStyle(.orange)
            }
            if detail==0 {Divider();footer}
        }
        .padding(.horizontal,18).padding(.vertical,16).frame(width:348).tint(mint).preferredColorScheme(.dark)
        .background(Color(red:0.132,green:0.137,blue:0.16))
        .overlayPreferenceValue(HelpAnchor.self){positions in
            if let key=currentHelp,let hint=positions[key] {
                GeometryReader { proxy in
                    let rect=proxy[hint.bounds]
                    let below=rect.midY<proxy.size.height/2
                    Text(hint.text)
                        .font(.system(size:12)).lineSpacing(3).foregroundStyle(Color.white)
                        .fixedSize(horizontal:false,vertical:true)
                        .padding(.horizontal,12).padding(.vertical,10)
                        .background(Color(red:0.225,green:0.235,blue:0.265),in:RoundedRectangle(cornerRadius:10))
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
        .onChange(of:model.pad){dismissHelp();page=0;detail=0}
        .onChange(of:model.options){
            dismissHelp();model.save()
            if m.practice && !interactive {model.off()}
        }
        .onChange(of:model.delay){dismissHelp();model.save()}
    }
}

// A status item can lack an on-screen anchor while macOS lays out the menu
// bar. Recheck after resizing, including page changes and connection banners.
func menuOrigin(_ frame:NSRect,visible:NSRect,anchor:NSRect?)->NSPoint {
    let safe=visible.insetBy(dx:6,dy:6)
    guard !visible.contains(frame) else{return frame.origin}
    let x=anchor.map{$0.midX-frame.width/2} ?? (safe.maxX-frame.width)
    return NSPoint(x:max(safe.minX,min(x,safe.maxX-frame.width)),
                   y:max(safe.minY,min(frame.minY,safe.maxY-frame.height)))
}

final class Delegate:NSObject,NSApplicationDelegate {
    let model=Model()
    private let panel=NSPopover()
    private var item:NSStatusItem!
    private var diagnosticTick=0.0
    func applicationDidFinishLaunching(_ notification:Notification){
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"waveform",accessibilityDescription:"Undertone")
        item.button?.target=self; item.button?.action=#selector(toggle)
        panel.behavior = .transient
        panel.hasFullSizeContent=true
        panel.animates=false;panel.appearance=NSAppearance(named:.darkAqua)
        let host=NSHostingController(rootView:Panel(model:model))
        host.sizingOptions=[.preferredContentSize]
        host.view.wantsLayer=true
        host.view.layer?.backgroundColor=NSColor(srgbRed:0.132,green:0.137,blue:0.16,alpha:1).cgColor
        panel.contentViewController=host
        for name in [NSWindow.didMoveNotification,NSWindow.didResizeNotification] {
            NotificationCenter.default.addObserver(self,selector:#selector(reposition(_:)),name:name,object:nil)
        }
        NotificationCenter.default.addObserver(self,selector:#selector(reposition(_:)),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        model.icon={ [weak self] active in
            let button=self?.item.button
            let waiting=active && self?.model.meter.connected==false
            button?.contentTintColor=waiting ? .systemOrange:active ? .systemGreen:nil
            button?.toolTip=waiting ? (self?.model.pad == .sony ? "DualSense 已断开，按 PS 键连接":self?.model.meter.status):"Undertone"
            if let self, CommandLine.arguments.contains("--diagnostics"),ProcessInfo.processInfo.systemUptime-self.diagnosticTick>0.9 {
                self.diagnosticTick=ProcessInfo.processInfo.systemUptime
                let m=self.model.meter
                let line="time=\(Int(Date().timeIntervalSince1970)) running=\(m.running) connected=\(m.connected) input=\(m.input) output=\(max(m.left,m.right)>0.001) mix=\(m.remixing) mixFailures=\(m.mixFailures) retrying=\(m.retrying) frames=\(m.mixFrames) signal=\(m.signalFrames) changed=\(m.modified) connections=\(m.connections) writes=\(m.writes) failures=\(m.writeErrors) lastError=\(m.lastWriteError) reports=\(m.reports) keys=\(m.keyMask.nonzeroBitCount) walls=\(m.walls) thumps=\(m.thumps) scrubTicks=\(m.swipes) reverbTicks=\(m.room) echoTicks=\(m.echo) status=\(m.status) error=\(m.error ?? "-")"
                try? line.write(to:FileManager.default.temporaryDirectory.appendingPathComponent("undertone-state.txt"),atomically:true,encoding:.utf8)
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(sleep),name:NSWorkspace.willSleepNotification,object:nil)
        DispatchQueue.main.async {
            self.show()
            if !CommandLine.arguments.contains("--paused") {self.model.enable()}
        }
    }
    @objc func sleep(){model.off()}
    @objc func toggle(){panel.isShown ? panel.performClose(nil):show()}
    @objc private func reposition(_ notification:Notification){
        guard panel.isShown,notification.name == NSApplication.didChangeScreenParametersNotification ||
                notification.object as? NSWindow === panel.contentViewController?.view.window else{return}
        DispatchQueue.main.async { [weak self] in self?.fitMenu() }
    }
    private func fitMenu(){
        guard panel.isShown,let window=panel.contentViewController?.view.window else{return}
        let anchor=item.button?.window?.frame
        let screen=anchor.flatMap { a in NSScreen.screens.first{$0.frame.contains(NSPoint(x:a.midX,y:a.midY))} }
        guard let visible=(screen ?? window.screen ?? NSScreen.main)?.visibleFrame else{return}
        let origin=menuOrigin(window.frame,visible:visible,anchor:screen == nil ? nil:anchor)
        if origin != window.frame.origin {window.setFrameOrigin(origin)}
    }
    private func show(){
        guard let button=item.button else{return}
        model.route=try? Route.current();model.loadDelay()
        NSApp.activate()
        panel.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        panel.contentViewController?.view.window?.makeKey()
        fitMenu()
        DispatchQueue.main.async { [weak self] in self?.fitMenu() }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool{show();return true}
    func applicationWillTerminate(_ notification:Notification){model.quit()}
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
