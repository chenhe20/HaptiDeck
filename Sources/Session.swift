import Foundation

struct Scope {
    var points=[UTPoint](repeating:UTPoint(),count:176)
    var cutoff:Float=0,wet:Float=0
    var phase:Float? {
        var ll:Float=0,rr:Float=0,lr:Float=0
        for p in points.suffix(36){ll+=p.ll;rr+=p.rr;lr+=p.lr}
        let norm=sqrt(ll*rr)
        return norm>0.0001 ? min(1,max(-1,lr/norm)):nil
    }
    mutating func read(_ bus:OpaquePointer){
        var data=[UTPoint](repeating:UTPoint(),count:points.count)
        let count=Int(utTraceRead(bus,&data,Int32(points.count)))
        if count>0 {points.removeFirst(count);points.append(contentsOf:data.prefix(count))}
    }
}
struct Meter {
    var linkOnly=false,leftReady=false,rightReady=false
    var linkStatus=""
    var bluetoothIssue:BluetoothIssue?
    var mixOffline=false,retrying=false,mixFailures=0
    var scope=Scope()
    var history=PlayHistory()
    var status = "等待连接"
    var imuL=0,imuR=0,hitsL=0,hitsR=0
    var fieldCue=FieldCue.ready
    var opens=0,closes=0,spread=0,returnSpeed=0
    var practice=false, performance="",gesture="",motionIssue=""
    var keyMask:UInt32=0, mixFrames:UInt64=0, signalFrames:UInt64=0
    var remixing=false,reports=0,connections=0,writes=0,writeErrors=0
    var walls=0,thumps=0,swipes=0,room=0,echo=0
    var modified:UInt64=0,lastWriteError:Int32=0
    var scene="静音"
    var pan:Float=0, glide:Float=0
    var route:Route?
    var running=false, testing=false, connected=false, input=false
    var left:Float=0, right:Float=0
    var speakerTest=false, lightTest=false, rgb:[UInt8]=[0,0,0]
    var error:String?
}
// Keep desired routing separate from the state of the actual audio callback.
// Static frame counts mean a stalled callback. Silence still advances frames.
struct MixRecovery {
    enum Action {case keep,restoreDry,retry}
    private static let waits:[Double]=[1,3,8,20]
    private(set) var failures=0
    private(set) var next:Double?
    private var checked=0.0,lastFrames:UInt64=0
    private var healthySince:Double?
    mutating func started(_ now:Double){
        next=nil;checked=now;lastFrames=0;healthySince=nil
    }
    mutating func failed(_ now:Double){
        healthySince=nil
        next=failures<Self.waits.count ? now+Self.waits[failures]:nil
        failures+=1
    }
    mutating func poll(now:Double,frames:UInt64?,enabled:Bool)->Action {
        guard enabled else {self=Self();return .keep}
        guard let frames else {
            guard let next,now>=next else{return .keep}
            self.next=nil
            return .retry
        }
        if frames==lastFrames {
            return now-checked>=0.65 ? .restoreDry:.keep
        }
        checked=now;lastFrames=frames
        if let healthySince {
            if now-healthySince>=3 {failures=0}
        } else {healthySince=now}
        return .keep
    }
}

final class Session {
    private let queue = DispatchQueue(label:"undertone.radio",qos:.userInteractive)
    private let sony=SonyRadio()
    private lazy var nintendo=NintendoRadio(queue:queue)
    private lazy var pro=SwitchRadio(queue:queue)
    private lazy var joy2=JoyCon2Radio(queue:queue)
    private var linkOnly=false,linkDeadline=0.0
    private var joyKeys:UInt32=0
    private var scope=Scope()
    private var switchHistory=PlayHistory()
    private var shoulders=UTShoulders(),shoulderBeat=BeatGuide()
    private var drums:JoyDrums?
    private var capture:Capture?
    private var timer:DispatchSourceTimer?
    private var pad=Pad.sony, options=Options()
    private var delay=0, testStart=0.0, testDeadline=0.0, lastRoute=0.0, lastConnect=0.0
    private var lastMeter=0.0,lastSignal=0.0, peakL:Float=0,peakR:Float=0
    private var silent=0, failed:String?
    private var practice=false
    private var testing=false, lightTest=false
    private var tones:SpeakerTest?
    private var pan:Float=0,glide:Float=0
    var update:((Meter)->Void)?
    private var time:Double {ProcessInfo.processInfo.systemUptime}
    func configure(_ options:Options,_ delay:Int) {
        queue.async {
            if (self.options.stage.audible != options.stage.audible || self.options.play.enabled != options.play.enabled),let bus=self.capture?.bus {utFlush(bus)}
            self.options=options;self.delay=delay;self.apply()
        }
    }
    private func apply(){
        if let b=capture?.bus {
            utParams(b,Float(options.intensity),Float(options.punch),Float(options.weight))
            utArticulation(b,Float(options.crisp),Float(options.density))
            utSpace(b,Float(options.stage.width),Float(options.stage.glide),options.stage.audible && !options.play.enabled && pad == .sony ? 1:0)
            if options.intensity==0 {utFlush(b)}
        }
    }
    func start(_ pad:Pad, test:Bool, lightTest:Bool=false,speakerTest:Bool=false,practice:Bool=false,linkOnly:Bool=false) {
        queue.async {
            self.failed=nil
            if self.pad != pad || linkOnly || test {
                self.shoulders=UTShoulders();self.shoulderBeat=BeatGuide()
            }
            self.pad=pad;self.practice=practice
            self.tones=speakerTest ? SpeakerTest():nil
            if linkOnly {
                self.linkOnly=true;self.linkDeadline=self.time+45
                self.testing=false;self.lightTest=false
            } else if practice {
                self.linkOnly=false
                self.testing=false;self.lightTest=false
            } else if test {
                self.testing=true;self.lightTest=lightTest;self.testStart=0;self.testDeadline=self.time+35
            } else {
                self.linkOnly=false;self.testing=false
                if pad == .sony && !self.connected {self.sony.connect();self.lastConnect=self.time}
                if self.capture==nil {self.beginTap()}
                if self.capture==nil {self.stopNow();return}
            }
            if self.timer==nil {
                if pad == .pro {self.pro.start()}
                if pad == .joy2 {self.joy2.start()}
                let t=DispatchSource.makeTimerSource(flags:.strict,queue:self.queue)
                let interval=DispatchTimeInterval.nanoseconds(1_000_000_000*pad.count/3000)
                t.schedule(deadline:.now(),repeating:interval,leeway:.microseconds(250))
                t.setEventHandler{ [weak self] in self?.render() }
                self.timer=t;t.resume()
            }
        }
    }
    private var wantsJoyMotion:Bool {pad.isJoy && options.play.motion && (options.play.dj || options.play.drumsEnabled) && options.play.volume>0}
    private var wantsMix:Bool {
        let ready:Bool
        if pad == .pro {ready=pro.connected && time-pro.stream.lastReport<1.5}
        else {ready=pad.originalSwitch ? nintendo.hasInput:connected}
        return ready && (options.play.dj || wantsJoyMotion) && options.play.playing
    }
    private var requestedMix=false
    private var recovery=MixRecovery()
    private func openDry(){
        do {capture=try Capture();apply()}
        catch {failed=error.localizedDescription}
    }
    private func openMix(){
        // The unmuted analysis tap remains available if construction fails.
        do {
            let replacement=try Capture(remixing:true)
            capture?.close()
            capture=replacement;scope=Scope();apply()
            recovery.started(time)
        } catch {
            #if DEBUG
            NSLog("HaptiDeck mixer unavailable: %@",error.localizedDescription)
            #endif
            if capture==nil {openDry()}
            recovery.failed(time)
        }
    }
    private func beginTap(){
        scope=Scope();recovery=MixRecovery()
        requestedMix=wantsMix
        if requestedMix {openMix()} else {openDry()}
    }
    func rescan(){
        queue.async {
            guard self.timer != nil,!self.connected else{return}
            if self.pad == .joy2 {self.joy2.close();self.joy2.start()}
            if self.pad == .pro {self.pro.close();self.pro.start()}
        }
    }
    func retryMix(){
        queue.async {
            guard self.wantsMix, self.capture != nil, self.capture?.remix==nil,
                  !self.testing && !self.practice else{return}
            self.recovery=MixRecovery()
            self.openMix()
        }
    }
    func cancelTest(){
        queue.async {
            self.testing=false;self.tones=nil
            if self.capture==nil && !self.linkOnly {self.stopNow()}
        }
    }
    func stop(){ queue.async {self.failed=nil;self.stopNow()} }
    func terminate(){queue.sync {stopNow()}}
    private func stopNow(){
        timer?.cancel();timer=nil;testing=false;practice=false;tones=nil
        shoulders=UTShoulders();shoulderBeat=BeatGuide()
        switchHistory=PlayHistory();drums=nil;linkOnly=false;joyKeys=0;joy2.close()
        capture?.close();capture=nil;sony.close();pro.close();nintendo.close();lastSignal=0;peakL=0;peakR=0;silent=0;lastConnect=0
        report()
    }
    private var connected:Bool { pad == .sony ? sony.connected : pad.originalSwitch ? nintendo.connected : pad == .joy2 ? joy2.connected : pro.connected }
    private func report(){
        var m=Meter()
        if let field=drums?.field {
            m.fieldCue=field.cue;m.opens=field.opens;m.closes=field.closes
            m.returnSpeed=Int(field.lastSpeed*100);m.spread=Int((field.spread*100).rounded())
        }
        m.hitsL=drums?.hitsL ?? 0;m.hitsR=drums?.hitsR ?? 0
        m.practice=practice;m.performance=sony.performance
        m.status=pad == .sony ? sony.status : pro.status
        m.walls=sony.resistanceWrites;m.thumps=sony.attackWrites
        m.swipes=sony.swipes;m.room=sony.roomTicks;m.echo=sony.echoTicks
        m.keyMask=sony.observed;m.reports=sony.inputCount
        m.connections=sony.connections;m.writes=sony.successes;m.writeErrors=sony.errors;m.lastWriteError=sony.lastError
        if pad.originalSwitch {
            m.gesture=drums?.display ?? ""
            m.imuL=nintendo.motionReports(.left);m.imuR=nintendo.motionReports(.right)
            if wantsJoyMotion && !testing && capture?.remix != nil {
                m.motionIssue=nintendo.motionIssue(now:time)
            }
            m.status=nintendo.status;m.reports=nintendo.reports;m.keyMask=nintendo.observed
            m.performance="";m.connections=nintendo.connections;m.writes=nintendo.writes
            m.writeErrors=nintendo.errors;m.lastWriteError=nintendo.lastError
        }
        if pad == .pro {
            m.bluetoothIssue=pro.issue;m.reports=pro.stream.reports;m.keyMask=joyKeys
            m.connections=pro.connections;m.writes=pro.writes;m.writeErrors=pro.errors;m.lastWriteError=0
            m.performance=""
        }
        if pad == .joy {
            m.leftReady=nintendo.ready(.left);m.rightReady=nintendo.ready(.right)
        } else if pad == .joy2 {
            let l=joy2.left,r=joy2.right
            m.bluetoothIssue=l.issue ?? r.issue
            m.leftReady=l.connected;m.rightReady=r.connected
            m.status=joy2.status;m.performance="";m.gesture=drums?.display ?? ""
            m.imuL=l.stream.samples;m.imuR=r.stream.samples
            if wantsJoyMotion && !testing && capture?.remix != nil {
                let missing=[l,r].filter{$0.connected && $0.stream.reports>45 && time-$0.stream.lastSample>1.25}
                if !missing.isEmpty {m.motionIssue="体感无信号"}
            }
            m.reports=l.stream.reports+r.stream.reports;m.keyMask=joyKeys
            m.connections=l.connections+r.connections;m.writes=l.writes+r.writes
            m.writeErrors=l.errors+r.errors;m.lastWriteError=0
        }
        m.linkOnly=linkOnly;m.linkStatus=m.status
        if let mix=capture?.remix {
            scope.cutoff=utRemixCutoff(mix);scope.wet=utRemixWet(mix)
            m.modified=utRemixChanged(mix)
            m.mixFrames=utRemixFrames(mix);m.remixing=m.mixFrames>0;m.signalFrames=utRemixSignal(mix)
        } else if wantsMix && capture != nil && !testing {
            m.mixOffline=true;m.retrying=recovery.next != nil
            m.status=m.retrying ? "原声 · 混音自动重试中":"原声 · 混音未连接"
            m.performance="原声"
        }
        m.mixFailures=recovery.failures
        if let bus=capture?.bus {scope.read(bus);m.scope=scope}
        if connected && !testing {m.history=pad == .sony ? sony.history:switchHistory}
        m.scene=sony.scene;m.pan=pan;m.glide=glide
        m.error=failed;m.route=capture?.route;m.running=capture != nil
        m.connected=connected;m.testing=testing;m.input=time-lastSignal<0.35
        m.speakerTest=testing && tones != nil
        m.lightTest=testing && lightTest;m.rgb=sony.color
        m.left=peakL;m.right=peakR
        peakL=0;peakR=0;lastMeter=time
        DispatchQueue.main.async { [weak self] in self?.update?(m) }
    }
    static func pulse(_ elapsed:Double) -> UTFrame {
        let u=elapsed.truncatingRemainder(dividingBy:0.38)
        guard u<0.16,elapsed<1.14 else{return UTFrame()}
        let amp=Float(0.32*sin(.pi*u/0.16))
        let v=amp*Float(sin(2 * .pi * 92 * u))
        return UTFrame(left: elapsed<0.38 || elapsed>=0.76 ? v:0,
                       right:elapsed>=0.38 ? v:0,impact:amp,weight:amp,accent:0,input:0,music:UTFeatures())
    }
    private func shoulderFeedback(_ input:PadInput,now:Double,grip:inout Grip) {
        guard !testing && connected && input.live else {
            shoulders=UTShoulders();shoulderBeat=BeatGuide()
            return
        }
        // A stale lane can disappear from a paired Joy-Con input mid-hold.
        // Only a fresh neutral report on that same lane counts as a release.
        var live:UInt8=3
        if pad.originalSwitch {live=nintendo.liveHands}
        if pad == .joy2 {
            live=0
            if joy2.left.connected && now-joy2.left.stream.lastReport<=0.28 {live |= 1}
            if joy2.right.connected && now-joy2.right.stream.lastReport<=0.28 {live |= 2}
        }
        let held:UInt8=(input.left>0.25 ? 1:0) | (input.right>0.25 ? 2:0)
        var taps:UInt8=0
        for key in input.events where now-key.time<=0.09 {
            if key.index == 10 {taps |= 1}
            if key.index == 11 {taps |= 2}
        }
        _=shoulderBeat.observe(grip,now:now)
        let level=options.play.dj ? Float(options.intensity):0
        let z=utNintendoShoulders(&shoulders,now,live,held,taps,level,grip.bass,grip.attack,
                                  Int32(shoulderBeat.bpm ?? 140))
        grip.left=max(grip.left,z.left);grip.right=max(grip.right,z.right)
        grip.impact=max(grip.impact,z.impact);grip.attack=max(grip.attack,z.impact)
        grip.weight=max(grip.weight,z.weight);grip.accent=max(grip.accent,z.accent)
    }
    private func render(){
        let now=time
        if now-lastRoute>0.8,let old=capture?.route {
            lastRoute=now
            if let current=try? Route.current(), current != old {
                capture?.close();capture=nil;delay=0;beginTap()
                if capture==nil {stopNow();return}
            }
        }
        if pad == .sony && !sony.connected && now-lastConnect>0.65 {lastConnect=now;sony.connect()}
        if pad.originalSwitch {nintendo.discover(pad,now:now)}
        if linkOnly && !testing {
            // Keep the link alive while paused, without tapping audio or playing cues.
            if pad.originalSwitch {
                _=nintendo.read(now:now)
                nintendo.send(Grip([]),now:now,idle:true)
            } else if pad == .joy2 {_=joy2.read(now:now)}
            else if pad == .pro {_=pro.read(now)}
            if connected {linkDeadline=now+45}
            else if now>linkDeadline {failed="连接超时，请重新配对";stopNow();return}
            if now-lastMeter>=0.15 {report()}
            return
        }
        if capture != nil && wantsMix != requestedMix {
            capture?.close();capture=nil;beginTap()
            if capture==nil {stopNow();return}
        }
        if capture != nil && !testing && !practice {
            switch recovery.poll(now:now,frames:capture?.remix.map(utRemixFrames),enabled:wantsMix) {
            case .keep: break
            case .retry: openMix()
            case .restoreDry:
                #if DEBUG
                NSLog("HaptiDeck mixer stalled. Restoring direct playback.")
                #endif
                capture?.close();capture=nil;scope=Scope();openDry()
                if capture==nil {stopNow();return}
                recovery.failed(time)
            }
        }
        var frames=[UTFrame](repeating:UTFrame(),count:pad.count)
        if let b=capture?.bus {
            _=utReadLive(b,&frames,Int32(pad.count),Int32(delay*3))
        }
        var testColor:[UInt8]?
        if testing {
            if now>testDeadline {testing=false;tones=nil;failed="未能完成测试，请检查蓝牙连接"}
            else if connected {
                if testStart==0 {testStart=now;testDeadline=now+12}
                let elapsed=now-testStart
                if let current=tones {
                    if current.ended {tones=nil;testing=false}
                    else {frames=current.next(count:pad.count)}
                } else if elapsed>(lightTest ? 2.16:1.23) {testing=false}
                else if lightTest {
                    frames=[UTFrame](repeating:UTFrame(),count:pad.count)
                    testColor=LightShow.test(elapsed)
                }
                else {for i in frames.indices {frames[i]=Self.pulse(elapsed+Double(i)/3000)}}
            }
            if !testing && capture==nil && !linkOnly {stopNow();return}
        }
        var grip=Grip(frames)
        let sense=wantsJoyMotion && !testing && capture?.remix != nil
        if pad.switchControls {
            let input=pad == .pro ? pro.read(now):pad == .joy2 ? joy2.read(now:now):nintendo.read(now:now)
            if pad.directBLE {joyKeys |= input.observed}
            if !connected {switchHistory=PlayHistory()}
            else if !testing {switchHistory.update(input,input,options.play,remix:capture?.remix != nil,now:now,nintendo:true)}
            if !testing && options.play.dj && Cue.apply(&frames,input,level:Float(options.intensity)) {
                grip=Grip(frames)
            }
            if !sense || !input.live {drums=nil}
            if !testing,let mix=capture?.remix {
                var control=options.play.dj ? input:PadInput()
                if sense && input.live {
                    if drums==nil {drums=JoyDrums()}
                    if let drums {
                        let result=drums.render(input,play:options.play,now:now,grip:&grip,intensity:options.intensity,samples:pad.count)
                        control.taps |= result.cut
                        utRemixVoice(mix,result.notes,Int32(result.notes.count))
                    }
                }
                utJoyField(mix,drums?.field.spread ?? 0,drums?.field.landing ?? -1,drums?.field.active==true ? 1:0)
                control.control(mix,options.play,drums?.bpm)
            }
            shoulderFeedback(input,now:now,grip:&grip)
        }
        pan=grip.pan;glide=grip.glide
        if grip.input>0.00002 {lastSignal=now}
        peakL=max(peakL,grip.left);peakR=max(peakR,grip.right)
        if connected {
            if grip.level>0.001 {silent=0} else {silent=min(500,silent+1)}
            if pad == .sony {
                var playback=options
                if playback.play.enabled {playback.stage.speaker=false}
                if practice {
                    playback.stage.speaker=false;playback.stage.triggers=false;playback.lightsEnabled=false
                    playback.play.aftershock=false
                }
                if testing {playback.play=PlayOptions()}
                if testing && tones==nil {playback.stage.speaker=false;playback.stage.triggers=false}
                if tones != nil {
                    playback.stage.speaker=true;playback.stage.triggers=false
                    playback.stage.volume=min(options.stage.volume,0.23);playback.lightsEnabled=false
                }
                sony.write(frames,grip,playback,now:now,testColor:testColor,remix:testing ? nil:capture?.remix)
            } else if pad == .joy2 && silent<6 {joy2.write(grip)}
            else if pad == .pro && silent<6 {pro.write(grip)}
        }
        if pad.originalSwitch {nintendo.send(grip,now:now,idle:silent>=6,motion:sense)}
        if now-lastMeter>=0.034 {report()}
    }
}
