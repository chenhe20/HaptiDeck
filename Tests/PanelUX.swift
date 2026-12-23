import AppKit
import SwiftUI

// No audio capture, hardware connection, or writes to the user’s preferences.
final class Model: ObservableObject {
    @Published var meter=Meter()
    @Published var pad:Pad = .sony
    @Published var options=Options.initial(for:.sony)
    @Published var delay=0.0
    @Published var pending=false
    var icon:((Bool)->Void)?
    var route:Route?
    func loadDelay(){}
    func quit(){}
    var choices=[String:Options]()
    func save(){choices[pad.rawValue]=options}
    func choose(_ next:Pad){
        let resume=meter.running
        off();pad=next;options=choices[next.rawValue] ?? Options.initial(for:next)
        if resume {enable()}
    }
    func connect(_ next:Pad){
        if next != pad {choose(next)}
        meter.linkOnly = !meter.running
    }
    func enable(test:Bool=false,lightTest:Bool=false,speakerTest:Bool=false,practice:Bool=false){
        if !practice && !test {meter.running=true;meter.linkOnly=false}
        meter.practice=practice;meter.testing=test
        meter.speakerTest=speakerTest;meter.lightTest=lightTest
    }
    func retryMix(){meter.mixOffline=false}
    func off(){meter=Meter()}
    func cancelTest(){meter.testing=false;meter.speakerTest=false;meter.lightTest=false}
}

@main struct PanelUX {
    @MainActor static func main() throws{
        let screen=NSRect(x:0,y:0,width:1920,height:1080)
        let usable=NSRect(x:0,y:0,width:1920,height:1050)
        let icon=NSRect(x:1387,y:1054,width:22,height:22)
        let anchor=MenuAnchor(button:icon,screen:screen,visible:usable,barHeight:30)!
        let size=NSSize(width:348,height:425)
        let home=anchor.frame(size)
        precondition(home.midX==1398 && home.maxY==1045)
        precondition(MenuAnchor(button:.zero,screen:screen,visible:usable)==nil)
        let parked=NSRect(x:1379,y:1112,width:38,height:30)
        precondition(MenuAnchor(button:parked,screen:screen,visible:usable)==nil)
        let menuClick=NSPoint(x:1398,y:1064)
        precondition(MenuAnchor(button:parked,screen:screen,visible:usable,click:menuClick,barHeight:30)?.frame(size)==home)
        let second=NSRect(x:-1440,y:0,width:1440,height:900)
        for x:CGFloat in [-1439,-700,-2] {
            let pt=NSPoint(x:x,y:889)
            precondition(MenuAnchor(button:icon,screen:screen,visible:usable,click:pt)==nil)
            let other=MenuAnchor(button:icon,screen:second,visible:second,click:pt)!
            precondition(second.contains(other.frame(size)))
            precondition(other.frame(size).maxY==871)
            if x == -700 {precondition(other.frame(size).midX==x)}
        }
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let icons=NSImage(size:NSSize(width:126,height:64),flipped:false){_ in
            for row in 0...1 {
                (row==0 ? NSColor.black:NSColor.white).setFill()
                NSBezierPath(rect:NSRect(x:0,y:row*32,width:126,height:32)).fill()
                for state in MenuGlyph.State.allCases {
                    let glyph=MenuGlyph.image(state,light:row==1)
                    precondition(!glyph.isTemplate)
                    glyph.draw(at:NSPoint(x:10+state.rawValue*42,y:7+row*32),from:.zero,operation:.sourceOver,fraction:1)
                }
            }
            return true
        }
        let sheet=NSBitmapImageRep(data:icons.tiffRepresentation!)!
        try sheet.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/panel/icons.png"))
        let trackingGuard=NotificationCenter.default.addObserver(forName:NSMenu.didBeginTrackingNotification,object:nil,queue:.main) { _ in
            preconditionFailure("An offscreen test must never display a menu")
        }
        defer {NotificationCenter.default.removeObserver(trackingGuard)}
        let delegate=Delegate()
        let model=delegate.model
        func checkMenu(){
            let start=delegate.contextMenu()
            precondition(start.items[0].title==ui("开启所有效果"))
            precondition(start.items.contains{$0.title==ui("设置") && $0.keyEquivalent==","})
            precondition(start.items.contains{$0.title==ui("连接手柄")})
            precondition(!start.items.contains{$0.title.contains("…") || $0.title.contains("...")})
            start.performActionForItem(at:0)
            precondition(model.effectsActive)
            let pause=delegate.contextMenu()
            precondition(pause.items[0].title==ui("暂停所有效果"))
            pause.performActionForItem(at:0)
            precondition(!model.effectsActive)
        }
        checkMenu()
        let window=DeckPanel(content:Panel(model:model))
        precondition(!window.canBecomeKey && !window.canBecomeMain && window.styleMask.contains(.nonactivatingPanel))
        let view=window.contentView!
        let testAnchor=MenuAnchor(button:icon.offsetBy(dx:-4800,dy:0),screen:screen.offsetBy(dx:-4800,dy:0),visible:usable.offsetBy(dx:-4800,dy:0),barHeight:30)!
        window.position(at:testAnchor)
        window.alphaValue=0
        window.orderFrontRegardless()
        defer {window.close()}
        func wait(_ duration:Double=0.06) {
            let until=Date().addingTimeInterval(duration)
            while let event=app.nextEvent(matching:.any,until:until,inMode:.default,dequeue:true) {
                app.sendEvent(event)
                if Date() >= until {break}
            }
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        @discardableResult func shot(_ name:String)->NSBitmapImageRep {
            wait(0.15)
            precondition(!window.isKeyWindow && !window.isMainWindow,name)
            precondition(window.frame.origin.x==home.origin.x-4800 && window.frame.maxY==home.maxY,name)
            precondition(view.fittingSize.height.rounded(.up)==view.bounds.height,name)
            let rect=view.bounds
            let rep=view.bitmapImageRepForCachingDisplay(in:rect)!
            view.cacheDisplay(in:rect,to:rep)
            try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/panel/"+name+".png"))
            precondition(rect.width==348 && rect.height<=570,name)
            return rep
        }
        func event(_ type:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat){
            app.postEvent(NSEvent.mouseEvent(with:type,location:CGPoint(x:x,y:view.bounds.height-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:type == .mouseMoved ? 0:1,pressure:type == .leftMouseDown ? 1:0)!,atStart:false)
        }
        func click(_ x:CGFloat,_ y:CGFloat){
            precondition(view.bounds.contains(CGPoint(x:x,y:y)))
            event(.leftMouseDown,x,y);event(.leftMouseUp,x,y)
            wait()
        }
        wait()
        // NSMenu tracking creates its own on-screen window even when the test
        // panel is transparent and offscreen. Drive the native control directly.
        func choose(_ x:CGFloat,_ y:CGFloat,_ text:String){
            let point=NSPoint(x:x,y:view.bounds.height-y)
            func picker(_ parent:NSView)->NSPopUpButton? {
                guard !parent.isHidden && parent.bounds.contains(parent.convert(point,from:nil)) else{return nil}
                if let button=parent as? NSPopUpButton {return button}
                for child in parent.subviews {
                    if let button=picker(child) {return button}
                }
                return nil
            }
            guard let button=picker(view),button.isEnabled,let menu=button.menu else{
                fatalError("No picker for "+text)
            }
            let index=menu.indexOfItem(withTitle:text)
            precondition(index>=0 && menu.items[index].isEnabled,text)
            button.selectItem(at:index)
            if button.action != nil {
                _=button.sendAction(button.action,to:button.target)
            } else {
                menu.performActionForItem(at:index)
            }
            wait()
        }
        func iceAt(_ rep:NSBitmapImageRep,_ x:Int,_ y:Int)->Bool {
            let color=rep.colorAt(x:x*rep.pixelsWide/348,y:y*rep.pixelsWide/348)!.usingColorSpace(.sRGB)!
            return color.blueComponent > 0.82 && color.blueComponent-color.redComponent > 0.10
        }
        let initial=shot("initial")
        func settingsFromFooter(){ click(317,view.bounds.height-30) }
        // The former header switch must not intercept input on the main panel.
        click(308,22);precondition(!model.effectsActive)
        precondition(iceAt(initial,302,153) && iceAt(initial,156,115))

        click(258,view.bounds.height-30)
        shot("guide-DualSense")
        for p in [Pad.pro,.classic,.joy,.joy2] {
            choose(290,31,p.rawValue)
            precondition(model.pad == .sony && !model.meter.running)
            shot("guide-"+p.rawValue)
        }
        click(160,view.bounds.height-32)
        precondition(model.pad == .joy2 && model.meter.linkOnly && !model.meter.running)
        shot("guide-scanning")
        model.meter.bluetoothIssue = .access;model.meter.linkStatus="请在隐私设置中允许蓝牙"
        shot("guide-permission")
        model.meter.bluetoothIssue = .off;model.meter.linkStatus="蓝牙未开启或不可用"
        shot("guide-power")
        model.meter.bluetoothIssue=nil;model.meter.linkStatus=""
        wait();click(160,view.bounds.height-32)
        precondition(!model.meter.linkOnly && !model.meter.running)
        click(160,view.bounds.height-32)
        precondition(model.meter.linkOnly)
        model.meter.leftReady=true;model.meter.connected=true
        shot("guide-left")
        model.meter.rightReady=true
        shot("guide-both")
        click(160,view.bounds.height-59)
        precondition(model.meter.running && !model.meter.linkOnly)
        model.off();model.choose(.sony);wait()

        // The test window is offscreen. Deliver local tracking events at the
        // actual question mark, independent of the user's mouse position.
        func region(_ parent:NSView)->HelpRegion? {
            if let zone=parent as? HelpRegion,zone.bounds.contains(zone.convert(NSPoint(x:82,y:115),from:view)){return zone}
            for child in parent.subviews {if let result=region(child){return result}}
            return nil
        }
        let zone=region(view)!
        precondition(zone.trackingAreas.contains{$0.options.contains([.mouseEnteredAndExited,.activeAlways,.inVisibleRect])})
        func tracking(_ type:NSEvent.EventType)->NSEvent {
            NSEvent.enterExitEvent(with:type,location:NSPoint(x:82,y:view.bounds.height-115),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,trackingNumber:0,userData:nil)!
        }
        zone.mouseEntered(with:tracking(.mouseEntered))
        let hover=shot("hover")
        zone.mouseExited(with:tracking(.mouseExited))
        let away=shot("away")
        precondition(iceAt(hover,78,115) && !iceAt(away,78,115))
        click(82,115)
        let pin=shot("pinned")
        precondition(iceAt(pin,78,115))
        click(82,115)
        precondition(!iceAt(shot("dismiss"),78,115))
        click(82,115);click(81,165)
        precondition(!iceAt(shot("bubble"),78,115) && model.options.stage.triggers)

        click(117,115);precondition(model.options.intensity==0)
        shot("minimum")
        click(279,115)
        precondition(model.options.intensity==1)
        shot("maximum")
        event(.leftMouseDown,270,115);event(.leftMouseDragged,171,115);wait()
        precondition((0.2...0.45).contains(model.options.intensity))
        event(.leftMouseDragged,236,115);wait()
        precondition((0.7...0.85).contains(model.options.intensity))
        event(.leftMouseUp,280,115);wait()
        precondition(model.options.intensity==1)
        click(312,153);precondition(!model.options.stage.triggers)
        click(142,189);shot("fine-short")
        click(31,31);wait(0.15);click(312,153);wait(0.15);click(142,189);wait(0.15)
        for y:CGFloat in [75,113,151,189,227,265,303] {click(162,y)}
        let o=model.options
        precondition([o.punch,o.weight,o.crisp,o.density,o.stage.width,o.stage.glide,o.stage.force].allSatisfy{$0>0.2 && $0<0.3})
        shot("fine")
        click(31,31);click(275,70)
        let play=shot("play")
        precondition([115,153,191].allSatisfy{iceAt(play,302,$0)})
        click(76,115);shot("dj-help");click(76,115)
        choose(290,229,"Drill · 三连镲")
        precondition(model.options.play.tone == .roll)
        click(279,267);click(236,305)
        precondition(model.options.play.sensitivity==1 && model.options.play.volume>0.7)
        shot("tone")
        click(312,115)
        let off=shot("dj-off")
        precondition(!model.options.play.dj && !iceAt(off,320,115))
        click(312,153);click(312,191)
        precondition(!model.options.play.interactive)
        shot("play-off");click(76,115);shot("dj-short");click(76,115)
        click(172,70);shot("scene")
        click(312,115);precondition(!model.options.lightsEnabled)
        choose(296,153,"关闭")
        precondition(!model.options.play.aftershock && !model.options.stage.speaker)
        choose(296,153,"空间声")
        precondition(model.options.stage.speaker)
        click(162,191);shot("speaker")
        click(275,70);click(312,115)
        click(172,70);shot("paused-speaker")
        choose(291,153,"低音余震")
        precondition(model.options.play.aftershock && !model.options.stage.speaker)
        click(312,115);click(275,70)
        click(249,view.bounds.height-30);precondition(model.meter.practice)
        shot("practice")
        click(249,view.bounds.height-30);precondition(!model.meter.practice)
        click(312,115);click(312,153);click(312,191)
        settingsFromFooter()
        precondition(!iceAt(shot("settings-paused"),298,68))
        click(311,68);precondition(model.meter.running)
        precondition(iceAt(shot("settings-waiting"),298,68))
        click(31,28);shot("waiting")
        settingsFromFooter()
        click(266,115);precondition(model.delay==300)
        click(153,115);precondition(model.delay.truncatingRemainder(dividingBy:5)==0)
        choose(289,153,"普通震动")
        precondition(model.options.output==2)
        for x:CGFloat in [209,260,310] {
            click(x,191)
            precondition(model.meter.testing && (model.meter.lightTest==(x==260)) && (model.meter.speakerTest==(x==310)))
            click(x,191);precondition(!model.meter.testing)
        }
        model.meter.connected=true;wait()
        click(56,226);shot("keys")
        model.meter.keyMask=(1<<19)-1;wait()
        shot("all-keys")
        click(31,31)
        model.meter.mixOffline=true;model.meter.status="原声 · 混音未连接"
        shot("offline")
        click(293,view.bounds.height-83)
        precondition(!model.meter.mixOffline)
        for pad in [Pad.pro,.classic,.joy,.joy2,.sony] {
            choose(145,view.bounds.height-30,pad.rawValue)
            precondition(model.pad==pad && model.meter.running)
            model.meter.status=pad == .pro ? "搜索中 · 请长按顶部 SYNC":"请先连接蓝牙"
            shot(pad.rawValue+"-waiting")
            model.meter.connected=true;model.meter.status=pad.rawValue;model.meter.remixing=true;model.meter.input=true
            shot(pad.rawValue)
            settingsFromFooter()
            precondition(iceAt(shot("settings-"+pad.rawValue),298,68))
            click(31,28)
            if pad.switchControls {
                let djX:CGFloat=pad.isJoy ? 80:312
                click(djX,178);precondition(!model.options.play.dj)
                click(djX,178);precondition(model.options.play.dj)
                if pad.isJoy {
                    precondition(model.options.play.motion && model.options.play.drumsEnabled)
                    click(312,178);precondition(!model.options.play.drumsEnabled && model.options.play.motion && model.options.play.dj)
                    shot("Drums-off-"+pad.rawValue)
                    click(193,178);precondition(!model.options.play.motion && model.options.play.dj)
                    click(193,178);precondition(model.options.play.motion && !model.options.play.drumsEnabled)
                    click(312,178);precondition(model.options.play.drumsEnabled)
                    wait(0.18)
                    precondition(model.options.play.leftTone == .kick && model.options.play.rightTone == .accent)
                    choose(114,216,"三连镲")
                    choose(287,216,"军鼓")
                    precondition(model.options.play.leftTone == .roll && model.options.play.rightTone == .snare)
                    click(312,178);wait(0.15);click(312,178);wait(0.15)
                    precondition(model.options.play.leftTone == .roll && model.options.play.rightTone == .snare)
                    shot("Kit-"+pad.rawValue)
                    click(276,178)
                    shot("Joy-Drums-Help")
                    click(276,178)
                    model.meter.gesture="接力 · 三连切片"
                    shot("Joy-Drums")
                    model.meter.gesture=""
                }
            }
        }
        model.meter.scope.points=(0..<176).map{ i in
            let a=Float(abs(sin(Double(i)*0.115))*0.51+0.04)
            return UTPoint(hi:a,lo: -a,l:a,r:a,ll:1,rr:1,lr:0.83)
        }
        model.meter.left=0.22;model.meter.right=0.41
        let savedOptions=model.options,savedMeter=model.meter
        model.pad = .joy2;model.meter.leftReady=true;model.meter.rightReady=true
        model.options=Options.initial(for:.joy2)
        model.meter.status="Joy-Con 2 L + R"
        let idle=shot("Field-ready")
        wait(4.2)
        let settled=shot("Field-idle")
        precondition(idle.pixelsHigh==settled.pixelsHigh)
        click(312,178);precondition(!model.options.play.drumsEnabled)
        shot("Field-only")
        click(312,178);precondition(model.options.play.drumsEnabled)
        model.meter.fieldCue = .wide;model.meter.spread=83;model.meter.gesture="声场 83%"
        let wide=shot("Field-wide")
        model.meter.fieldCue = .close;model.meter.returnSpeed=92;model.meter.gesture=""
        let fast=shot("Field-fast")
        model.meter.returnSpeed=4
        let slow=shot("Field-slow")
        precondition([fast,slow,wide].allSatisfy{$0.pixelsHigh==idle.pixelsHigh})
        model.pad = .sony;model.options=savedOptions;model.meter=savedMeter
        var history=PlayHistory()
        for i in [0,3,8,1,2,9] {
            var raw=PadInput();raw.live=true;raw.events=[KeyStroke(index:i,time:1)]
            history.update(raw,raw,PlayOptions(dj:true),remix:true,now:1)
        }
        model.pad = .joy
        model.options=Options.initial(for:.joy)
        model.meter.history=history
        model.meter.motionIssue="左右体感无信号"
        model.meter.gesture=""
        model.meter.leftReady=true;model.meter.rightReady=true
        precondition(history.hint=="四分之一拍循环")
        let failedIMU=shot("Joy-imu-missing-R")
        model.meter.motionIssue=""
        let restoredIMU=shot("Joy-imu-restored-R")
        precondition(failedIMU.pixelsHigh==restoredIMU.pixelsHigh)
        model.pad = .sony;model.options=savedOptions;model.meter=savedMeter
        for pad in [Pad.sony,.classic,.joy] {
            let count=pad == .sony ? 19:pad.isJoy ? 21:18
            for n in 0..<count where n != 18 || pad == .sony {
                let key=KeyStroke(index:n,time:1)
                if let symbol=PadGlyph(key:key,pad:pad,latest:true).symbol {
                    precondition(NSImage(systemSymbolName:symbol,accessibilityDescription:nil) != nil,symbol)
                }
            }
            model.pad=pad
            var trail=PlayHistory()
            let rows=pad == .sony ? [[11,0,2,11,0,11],[0,1,2,3,8,9],[4,5,6,7,10,11],[12,13,14,15,16,17],[0,1,2,3,17,18]]:[[0,1,2,3,8,9],[4,5,6,7,10,11],[12,13,14,15,16,17]]
            for (j,group) in (rows+(pad.isJoy ? [[8,9,10,11,19,20]]:[])).enumerated() {
                var raw=PadInput();raw.live=true;raw.events=group.map{KeyStroke(index:$0,time:1)}
                trail.update(raw,raw,PlayOptions(dj:true,keys:true),remix:true,now:1,nintendo:pad != .sony)
                model.meter.history=trail;shot("glyph-\(pad.rawValue)-\(j)")
            }
        }
        model.pad = .sony
        var moves=PlayHistory()
        let swipes=[PadInput(live:true,lx:0.9),PadInput(live:true,ly:0.7),
                    PadInput(live:true,ry: -0.7),PadInput(live:true,room:0.5),
                    PadInput(live:true,scratch: -0.8),PadInput(live:true,scratch:0.7)]
        for (i,raw) in swipes.enumerated() {
            moves.update(raw,raw,PlayOptions(dj:true),remix:true,now:Double(i)*0.15)
        }
        precondition(moves.strokes.count==6 && moves.hint=="搓碟 ▶")
        model.meter.history=moves;shot("gesture-strip")
        var turn=PlayHistory()
        for (i,stick) in [PadInput(live:true,ly:0.8),PadInput(live:true,lx: -0.8),
                           PadInput(live:true,ry: -0.8),PadInput(live:true,rx:0.8),
                           PadInput(live:true,ly:0.8),PadInput(live:true,lx: -0.8)].enumerated() {
            turn.update(stick,stick,PlayOptions(dj:true),remix:true,now:Double(i)*0.2)
            if i==1 {model.meter.history=turn;shot("stick-pair")}
        }
        model.meter.history=turn;shot("stick-six")
        func stickStrip(_ pad:Pad)->[NSColor] {
            model.pad=pad
            let rep=shot("stick-six-"+pad.rawValue)
            let scale=rep.pixelsWide/348
            var pixels=[NSColor]()
            for y in 24*scale..<48*scale {
                for x in 30*scale..<198*scale {pixels.append(rep.colorAt(x:x,y:y)!)}
            }
            return pixels
        }
        let proStrip=stickStrip(.classic)
        precondition(Set(proStrip).count>8,"Empty stick strip")
        for pad in [Pad.pro,.joy,.joy2] {
            precondition(stickStrip(pad)==proStrip,"Stick strip differs from Switch Pro on "+pad.rawValue)
        }
        model.pad = .joy2
        var wrists=PlayHistory()
        let hands:[SwitchSide]=[.right,.right,.right,.left,.right,.left]
        for (i,side) in hands.enumerated() {
            let raw=PadInput(joyHits:[JoyHit(side:side,power:1,time:Double(i))],live:true)
            wrists.update(raw,raw,PlayOptions(motion:true),remix:true,now:Double(i),nintendo:true)
        }
        precondition(wrists.strokes.count==6 && wrists.hint.isEmpty)
        model.meter.gesture="左 · 底鼓"
        model.meter.history=wrists;shot("wrist-strip")
        model.meter.gesture=""
        model.pad = .sony
        model.meter.history=history;shot("sequence")
        model.meter.input=false;model.meter.scope=Scope();shot("silence")
        precondition(model.options.play.tone == .roll && model.options.output==2)
        settingsFromFooter();click(311,68);precondition(!model.meter.running)
        // Run the language picker and menu routes in this test process only.
        let previous=UserDefaults.standard.string(forKey:DeckLanguage.key)
        defer { UserDefaults.standard.set(previous,forKey:DeckLanguage.key) }
        func navigate(_ page:Int){
            NotificationCenter.default.post(name:Notification.Name("HaptiDeck.page"),object:page)
            wait()
        }
        navigate(2)
        choose(277,229,"English")
        precondition(ui("连接手柄")=="Connect Controller")
        shot("settings-en")
        checkMenu()
        navigate(3)
        shot("guide-en")
        choose(290,31,Pad.pro.rawValue)
        shot("guide-pro-en")
        navigate(0)
        click(40,70);shot("haptics-en")
        click(171,70);shot("scene-en")
        click(276,70);shot("play-en")
        model.meter.practice=true;model.meter.connected=true
        shot("practice-connected-en")
        model.off();wait()
        for pad in [Pad.joy,.joy2] {
            model.choose(pad);wait();shot(pad.rawValue+"-en")
            precondition(ui("右 · 三连镲")=="R · Hat triplets")
            choose(116,145,"Woodblock");choose(274,145,"Rim + hat")
            precondition(model.options.play.leftTone == .wood && model.options.play.rightTone == .accent)
            let dj=model.options.play.dj,drum=model.options.play.motion
            click(80,107);precondition(model.options.play.dj != dj && model.options.play.motion==drum)
            click(80,107);click(193,107);precondition(model.options.play.dj==dj && model.options.play.motion != drum)
            click(193,107);click(312,107);precondition(!model.options.play.drumsEnabled && model.options.play.motion)
            click(312,107);precondition(model.options.play.drumsEnabled)
        }
        navigate(2)
        // The Bluetooth picker is specific to DualSense.
        choose(277,191,"简体中文")
        precondition(ui("连接手柄")=="连接手柄")
        shot("settings-zh")
        print("Panel UX passed. Screenshots in .build/panel/")
    }
}
