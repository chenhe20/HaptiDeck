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
private struct HelpAnchor:PreferenceKey {
    static let defaultValue:[String:Anchor<CGRect>]=[:]
    static func reduce(value:inout [String:Anchor<CGRect>],nextValue:()->[String:Anchor<CGRect>]){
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
        if !m.connected {return sony ? SonyRadio.waiting:model.pad.originalSwitch ? m.status:"等待连接"}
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
                if pinned==tip {dismissHelp()} else {pinned=tip}
            } label:{
                Image(systemName:currentHelp==tip ? "questionmark.circle.fill":"questionmark.circle")
                    .font(.system(size:13)).foregroundStyle(currentHelp==tip ? mint:Color.white.opacity(0.54))
                    .frame(width:22,height:26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text+"说明")
            .accessibilityHint(tip)
            .onHover{inside in
                if inside {
                    if pinned != tip {pinned=nil}
                    hovered=tip
                } else if hovered==tip {hovered=nil}
            }
            .anchorPreference(key:HelpAnchor.self,value:.bounds){[tip:$0]}
        }
    }
    private func slider(_ title:String,_ v:Binding<Double>,_ tip:String)->some View {
        HStack(spacing:10){
            name(title,tip).frame(width:89,alignment:.leading)
            Slider(value:v,in:0...1).controlSize(.small).accessibilityLabel(title)
            Text("\(Int((v.wrappedValue*100).rounded()))%").font(.system(size:12).monospacedDigit())
                .foregroundStyle(.secondary).frame(width:40,alignment:.trailing)
        }.frame(height:30)
    }
    private func effect(_ title:String,_ enabled:Binding<Bool>,_ tip:String)->some View {
        HStack(spacing:8){
            name(title,tip);Spacer(minLength:8)
            Toggle(title,isOn:enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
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
            .help("左侧是实时波形，底边显示左右震动或滤波通带。右侧越竖越同相，越横越反相。")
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
                .toggleStyle(.switch).labelsHidden().accessibilityLabel("音乐触感")
                .help(active ? "停止所有效果":"跟随系统正在播放的音乐")
        }.frame(height:30)
    }
    private var touch:some View {
        VStack(spacing:8) {
            slider("震动强度",$model.options.intensity,"调整两侧握把的震动力度，不改变灯光或扬声器音量。")
            if sony {
                effect("自适应扳机",$model.options.stage.triggers,"两侧都有阻力。L2 随低音加重，R2 随鼓点短弹，静音时释放。")
            }
            if model.pad.originalSwitch {
                effect("DJ 互动",$model.options.play.dj,"摇杆滑音和滤波，肩键切片，ZL / ZR 降调和升调。影响系统声音。")
            }
            Button{detail=1} label:{
                HStack{Label("触感微调",systemImage:"slider.horizontal.3");Spacer();Image(systemName:"chevron.right").font(.caption)}
                    .contentShape(Rectangle()).frame(height:28)
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
    }
    private var fine:some View {
        VStack(spacing:8){
            slider("鼓点冲击",$model.options.punch,"强化底鼓起音的冲击。")
            slider("低音厚度",$model.options.weight,"控制低音尾部的力度。")
            slider("清脆度",$model.options.crisp,"增加鼓头的高频触感和右侧敲击。")
            slider("节奏密度",$model.options.density,"提高后捕捉更密的节奏，调到零可关闭额外敲击。")
            slider("空间震动",$model.options.stage.width,"跟随左右声道的强弱分配两侧震动。")
            slider("低音滑行",$model.options.stage.glide,"低音连续升高或降低时产生短暂的滑动感。")
            if sony && model.options.stage.triggers {
                slider("扳机力度",$model.options.stage.force,"调整双侧基础阻力与重拍力度。拉到零可完全释放。")
            }
        }
    }
    private var scene:some View {
        VStack(spacing:8) {
            effect("灯光",$model.options.lightsEnabled,"重拍闪亮，效果混入越多越偏玫红。")
            if model.options.lightsEnabled {
                slider("亮度",$model.options.stage.brightness,"调整 DualSense 灯条亮度。")
            }
            choice("扬声器","低音余震在重拍后合成短回响。空间声会外放系统声音，包括耳机中的其他应用。演奏时自动暂停空间声。"){
                Picker("扬声器",selection:speaker){
                    Text("关闭").tag(0);Text("低音余震").tag(1)
                    Text(model.options.play.interactive ? "空间声（暂停）":"空间声").tag(2).disabled(model.options.play.interactive)
                }
            }
            if speaker.wrappedValue==1 {
                slider("音量",$model.options.play.volume,"调整低音余震和演奏的音量。")
            } else if speaker.wrappedValue==2 && !model.options.play.interactive {
                slider("外放音量",$model.options.stage.volume,"手柄可能播放其他应用的声音，耳机播放时也会外放。")
            }
        }
    }
    private var play:some View {
        VStack(spacing:8){
            effect("DJ 互动",$model.options.play.dj,"触摸板左右搓碟，按下刹车。\n按住 L3 倾斜加混响，R3 倾斜加回声。\n左杆滑音，右杆扫频，L1 / R1 循环。\n□ 打碟　× 下坠　○ 回声　△ 三连切片\n影响默认输出，包括通话和通知。")
            effect("扳机乐器",$model.options.play.keys,"L2 弹贝斯，R2 弹合成音。混音时还可按深浅让原曲向下或向上滑音。")
            effect("体感乐器",$model.options.play.motion,"轻甩手腕敲击，回腕后再敲。动作越快声音越强。")
            if model.options.play.motion {
                choice("音色","短闭镲适合切分，三连镲跟随节拍滚奏，边击更干脆。"){
                    Picker("音色",selection:$model.options.play.tone){
                        ForEach(Percussion.allCases,id:\.self){Text($0.rawValue).tag($0)}
                    }
                }
                slider("灵敏度",$model.options.play.sensitivity,"数值越高，越轻的转腕也能触发。误触时调低。")
            }
            if model.options.play.interactive {
                slider("演奏音量",$model.options.play.volume,"控制演奏、混音深度和低音余震。调到零恢复原声。")
            }
        }
    }
    private var settings:some View {
        VStack(spacing:8){
            HStack(spacing:8) {
                name("触感延后","震动早于声音时增加延迟，按播放设备保存。当前设备为"+(model.route?.name ?? "系统默认输出"))
                Slider(value:$model.delay,in:0...300,step:5).controlSize(.small).accessibilityLabel("触感延后")
                Text("\(Int(model.delay)) ms").monospacedDigit().foregroundStyle(.secondary).frame(width:54,alignment:.trailing)
            }.frame(height:30)
            if sony {
                choice("蓝牙输出","自动优先使用双声道波形。链路拥堵或使用扬声器时切换普通震动。"){
                    Picker("蓝牙输出",selection:$model.options.output) {
                        Text("自动").tag(0);Text("波形").tag(1);Text("普通震动").tag(2)
                    }
                }
            }
            HStack(spacing:8) {
                name("测试","测试握把、灯色或扬声器。扬声器播放三个上行音。")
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
                    name("按键",missing.isEmpty ? "本次连接已收到全部按键。":"本次连接还没收到\n"+missing.joined(separator:"  "))
                    Spacer()
                    Text("\(19-missing.count) / 19").monospacedDigit().foregroundStyle(.secondary)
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
            .help(model.pad.originalSwitch ? "在系统蓝牙设置中配对。左右 Joy-Con 分别连接，双手自动分声道。":sony ? "通过系统蓝牙连接 DualSense。":"开启后长按顶部 SYNC，建立临时连接。")
            Spacer()
            if sony && (m.practice || (page==2 && interactive && !m.running && !m.testing)) {
                Button(m.practice ? "结束试奏":"自由试奏"){
                    m.practice ? model.off():model.enable(practice:true)
                }.help("仅使用手柄乐器，不采集系统声音。")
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
            } else if active && (m.status.contains("拥堵") || m.status.contains("失败") || m.status.contains("中断")) {
                Text(m.status).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            }
            if detail==0 {Divider();footer}
        }
        .padding(.horizontal,18).padding(.vertical,16).frame(width:348).tint(mint).preferredColorScheme(.dark)
        .background(Color(red:0.132,green:0.137,blue:0.16))
        .overlayPreferenceValue(HelpAnchor.self){positions in
            if let tip=currentHelp,let anchor=positions[tip] {
                GeometryReader { proxy in
                    let rect=proxy[anchor]
                    let below=rect.midY<proxy.size.height/2
                    Text(tip)
                        .font(.system(size:12)).lineSpacing(3).foregroundStyle(Color.white)
                        .fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:proxy.size.width-60,alignment:.leading)
                        .padding(.horizontal,12).padding(.vertical,10)
                        .background(Color(red:0.225,green:0.235,blue:0.265),in:RoundedRectangle(cornerRadius:10))
                        .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(Color.white.opacity(0.14)))
                        .shadow(color:.black.opacity(0.38),radius:8,y:3)
                        .frame(width:proxy.size.width,height:below ? proxy.size.height-rect.maxY : rect.minY,
                               alignment:below ? .top:.bottom)
                        .offset(y:below ? rect.maxY+4 : -4)
                }.allowsHitTesting(false)
            }
        }
        .onDisappear{dismissHelp()}
        .onChange(of:page){dismissHelp()}
        .onChange(of:detail){dismissHelp()}
        .onChange(of:model.pad){dismissHelp();page=0;detail=0}
        .onChange(of:model.options){dismissHelp();model.save()}
        .onChange(of:model.delay){dismissHelp();model.save()}
    }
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
        panel.animates=false;panel.appearance=NSAppearance(named:.darkAqua)
        let host=NSHostingController(rootView:Panel(model:model))
        host.sizingOptions=[.preferredContentSize]
        panel.contentViewController=host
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
            self.model.enable()
        }
    }
    @objc func sleep(){model.off()}
    @objc func toggle(){panel.isShown ? panel.performClose(nil):show()}
    private func show(){
        guard let button=item.button else{return}
        model.route=try? Route.current();model.loadDelay()
        NSApp.activate()
        panel.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        panel.contentViewController?.view.window?.makeKey()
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
