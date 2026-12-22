import AppKit
import SwiftUI

// No audio capture, hardware connection, or writes to the user’s preferences.
final class Model: ObservableObject {
    @Published var meter=Meter()
    @Published var pad:Pad = .sony
    @Published var options=Options.initial(for:.sony)
    @Published var delay=0.0
    @Published var pending=false
    var choices=[String:Options]()
    func save(){choices[pad.rawValue]=options}
    func choose(_ next:Pad){
        let resume=meter.running
        off();pad=next;options=choices[next.rawValue] ?? Options.initial(for:next)
        if resume {enable()}
    }
    func enable(test:Bool=false,lightTest:Bool=false,speakerTest:Bool=false,practice:Bool=false){
        if !practice && !test {meter.running=true}
        meter.practice=practice;meter.testing=test
        meter.speakerTest=speakerTest;meter.lightTest=lightTest
    }
    func retryMix(){meter.mixOffline=false}
    func off(){meter=Meter()}
    func cancelTest(){meter.testing=false;meter.speakerTest=false;meter.lightTest=false}
}

@main struct PanelUX {
    @MainActor static func main() throws{
        let screen=NSRect(x:0,y:0,width:1920,height:1050)
        var frame=NSRect(x:0,y:691,width:374,height:425)
        frame.origin=menuOrigin(frame,visible:screen,anchor:nil)
        precondition(screen.contains(frame))
        precondition(menuOrigin(frame,visible:screen,anchor:nil)==frame.origin)
        let external=NSRect(x:-1440,y:0,width:1440,height:880)
        frame.origin=menuOrigin(frame,visible:external,anchor:NSRect(x:-1440,y:880,width:24,height:20))
        precondition(external.contains(frame))
        let app=NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.finishLaunching()
        let model=Model()
        let view=NSHostingView(rootView:Panel(model:model))
        let window=NSWindow(contentRect:NSRect(origin:NSPoint(x:-3200,y:0),size:view.fittingSize),styleMask:[.borderless],backing:.buffered,defer:false)
        window.contentView=view;window.appearance=NSAppearance(named:.darkAqua)
        window.acceptsMouseMovedEvents=true
        window.isReleasedWhenClosed=false
        window.alphaValue=0
        window.orderFrontRegardless()
        defer {window.close()}
        func wait(_ duration:Double=0.06) {
            let until=Date().addingTimeInterval(duration)
            while let event=app.nextEvent(matching:.any,until:until,inMode:.default,dequeue:true) {
                app.sendEvent(event)
                if Date() >= until {break}
            }
            window.setContentSize(view.fittingSize)
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        @discardableResult func shot(_ name:String)->NSBitmapImageRep {
            wait(0.15)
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
        func choose(_ x:CGFloat,_ y:CGFloat,_ text:String){
            let token=NotificationCenter.default.addObserver(forName:NSMenu.didBeginTrackingNotification,object:nil,queue:.main){ notification in
                guard let menu=notification.object as? NSMenu else{return}
                let index=menu.indexOfItem(withTitle:text)
                RunLoop.main.perform(inModes:[.eventTracking]){
                    menu.cancelTracking()
                    precondition(index>=0 && menu.items[index].isEnabled,text)
                    menu.performActionForItem(at:index)
                }
            }
            click(x,y)
            NotificationCenter.default.removeObserver(token)
        }
        func mintAt(_ rep:NSBitmapImageRep,_ x:Int,_ y:Int)->Bool {
            let color=rep.colorAt(x:x*rep.pixelsWide/348,y:y*rep.pixelsWide/348)!.usingColorSpace(.sRGB)!
            return color.greenComponent > 0.8 && color.greenComponent-color.redComponent > 0.1
        }
        let initial=shot("initial")
        precondition(!mintAt(initial,298,31))
        precondition(mintAt(initial,302,159) && mintAt(initial,156,121))

        // SwiftUI checks the global pointer. Position a transparent window under it,
        // send local events and move it back without moving the user's pointer.
        let cursor=NSEvent.mouseLocation
        window.setFrameOrigin(NSPoint(x:cursor.x-82,y:cursor.y-view.bounds.height+121))
        event(.mouseMoved,82,121)
        let hover=shot("hover")
        window.setFrameOrigin(NSPoint(x:-3200,y:0))
        event(.mouseMoved,150,121)
        let away=shot("away")
        precondition(mintAt(hover,78,121) && !mintAt(away,78,121))
        click(82,121)
        let pin=shot("pinned")
        precondition(mintAt(pin,78,121))
        click(82,121)
        precondition(!mintAt(shot("dismiss"),78,121))
        click(82,121);click(81,155)
        precondition(!mintAt(shot("bubble"),78,121) && model.options.stage.triggers)

        click(117,121);precondition(model.options.intensity==0)
        shot("minimum")
        click(279,121)
        precondition(model.options.intensity==1)
        shot("maximum")
        event(.leftMouseDown,270,121);event(.leftMouseDragged,171,121);wait()
        precondition((0.2...0.45).contains(model.options.intensity))
        event(.leftMouseDragged,236,121);wait()
        precondition((0.7...0.85).contains(model.options.intensity))
        event(.leftMouseUp,280,121);wait()
        precondition(model.options.intensity==1)
        click(312,159);precondition(!model.options.stage.triggers)
        click(142,195);shot("fine-short")
        click(31,31);click(312,159);click(142,195)
        for y:CGFloat in [75,113,151,189,227,265,303] {click(162,y)}
        let o=model.options
        precondition([o.punch,o.weight,o.crisp,o.density,o.stage.width,o.stage.glide,o.stage.force].allSatisfy{$0>0.2 && $0<0.3})
        shot("fine")
        click(31,31);click(275,76)
        let play=shot("play")
        precondition([121,159,197].allSatisfy{mintAt(play,302,$0)})
        click(76,121);shot("dj-help");click(76,121)
        choose(290,235,"Drill · 三连镲")
        precondition(model.options.play.tone == .roll)
        click(279,273);click(236,311)
        precondition(model.options.play.sensitivity==1 && model.options.play.volume>0.7)
        shot("tone")
        click(312,121)
        let off=shot("dj-off")
        precondition(!model.options.play.dj && !mintAt(off,320,121))
        click(312,159);click(312,197)
        precondition(!model.options.play.interactive)
        shot("play-off");click(76,121);shot("dj-short");click(76,121)
        click(172,76);shot("scene")
        click(312,121);precondition(!model.options.lightsEnabled)
        choose(296,159,"关闭")
        precondition(!model.options.play.aftershock && !model.options.stage.speaker)
        choose(296,159,"空间声")
        precondition(model.options.stage.speaker)
        click(162,197);shot("speaker")
        click(275,76);click(312,121)
        click(172,76);shot("paused-speaker")
        choose(291,159,"低音余震")
        precondition(model.options.play.aftershock && !model.options.stage.speaker)
        click(312,121);click(275,76)
        click(289,view.bounds.height-30);precondition(model.meter.practice)
        shot("practice")
        click(312,230);precondition(!model.meter.practice)
        click(312,121);click(312,159);click(312,197)
        click(308,31);precondition(model.meter.running)
        shot("waiting")
        click(263,31);shot("settings-waiting")
        click(266,75);precondition(model.delay==300)
        click(153,75);precondition(model.delay.truncatingRemainder(dividingBy:5)==0)
        choose(289,113,"普通震动")
        precondition(model.options.output==2)
        for x:CGFloat in [209,260,310] {
            click(x,151)
            precondition(model.meter.testing && (model.meter.lightTest==(x==260)) && (model.meter.speakerTest==(x==310)))
            click(x,151);precondition(!model.meter.testing)
        }
        model.meter.connected=true;wait()
        click(56,186);shot("keys")
        model.meter.keyMask=(1<<19)-1;wait()
        shot("all-keys")
        click(31,31)
        model.meter.mixOffline=true;model.meter.status="原声 · 混音未连接"
        shot("offline")
        click(293,view.bounds.height-83)
        precondition(!model.meter.mixOffline)
        for pad in [Pad.pro,.classic,.joy,.sony] {
            choose(145,view.bounds.height-30,pad.rawValue)
            precondition(model.pad==pad && model.meter.running)
            model.meter.status=pad == .pro ? "搜索中 · 请长按顶部 SYNC":"请先连接蓝牙"
            shot(pad.rawValue+"-waiting")
            model.meter.connected=true;model.meter.status=pad.rawValue;model.meter.remixing=true
            shot(pad.rawValue)
            if pad.originalSwitch {
                click(312,222);precondition(!model.options.play.dj)
                click(312,222);precondition(model.options.play.dj)
            }
        }
        precondition(model.options.play.tone == .roll && model.options.output==2)
        click(308,31);precondition(!model.meter.running)
        print("Panel UX passed. Screenshots in .build/panel/")
    }
}
