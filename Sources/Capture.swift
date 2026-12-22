import CoreAudio
import Foundation

struct Failure: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private func check(_ code: OSStatus, _ task: String) throws {
    if code != noErr { throw Failure("\(task)失败 (\(code))，请检查系统音频录制权限") }
}

private func property<T>(_ id: AudioObjectID, _ key: AudioObjectPropertySelector, _ initial: T) throws -> T {
    var addr = AudioObjectPropertyAddress(mSelector:key, mScope:kAudioObjectPropertyScopeGlobal, mElement:0)
    var size = UInt32(MemoryLayout<T>.size)
    var result = initial
    try withUnsafeMutableBytes(of: &result) { ptr in
        try check(AudioObjectGetPropertyData(id, &addr, 0, nil, &size, ptr.baseAddress!), "读取音频设备")
    }
    return result
}

struct Route: Equatable {
    let id: AudioObjectID
    let rate: Double
    let name: String
    let uid: String
    static func current() throws -> Route {
        let device = try property(AudioObjectID(kAudioObjectSystemObject),kAudioHardwarePropertyDefaultOutputDevice,UInt32(0))
        let rate = try property(device,kAudioDevicePropertyNominalSampleRate,0.0)
        func string(_ key: AudioObjectPropertySelector) throws -> String {
            let s: Unmanaged<CFString>? = try property(device,key,nil as Unmanaged<CFString>?)
            return (s?.takeRetainedValue() as String?) ?? ""
        }
        return try Route(id:device,rate:rate,name:string(kAudioObjectPropertyName),uid:string(kAudioDevicePropertyDeviceUID))
    }
}

final class Capture {
    private var tap: AudioObjectID = 0
    private var aggregate: AudioObjectID = 0
    private var proc: AudioDeviceIOProcID?
    private let callback = DispatchQueue(label:"undertone.input",qos:.userInteractive)
    private(set) var bus: OpaquePointer?
    let route: Route
    private(set) var remix:OpaquePointer?
    private let requested:Bool
    init(remixing:Bool=false) throws {
        requested=remixing
        route = try Route.current()
        do { try open() } catch { close(); throw error }
    }
    // One stereo tap and one stereo output share the device clock. Reject
    // aggregates that also expose physical inputs or multiple output streams.
    private func stereo(_ scope:AudioObjectPropertyScope) throws -> Bool {
        var key=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyStreams,mScope:scope,mElement:0)
        var n:UInt32=0,stream:UInt32=0
        try check(AudioObjectGetPropertyDataSize(aggregate,&key,0,nil,&n),"读取声道")
        guard n==4 else{return false}
        try check(AudioObjectGetPropertyData(aggregate,&key,0,nil,&n,&stream),"读取音频流")
        let f=try property(stream,kAudioStreamPropertyVirtualFormat,AudioStreamBasicDescription())
        return f.mFormatID==kAudioFormatLinearPCM && f.mFormatFlags & kAudioFormatFlagIsFloat != 0 &&
               f.mChannelsPerFrame==2 && f.mBytesPerFrame==8 && f.mSampleRate==route.rate
    }
    private func open() throws {
        let tapSpec:CATapDescription
        if requested {
            var key=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyTranslatePIDToProcessObject,
                                                mScope:kAudioObjectPropertyScopeGlobal,mElement:0)
            var pid=getpid(),me:AudioObjectID=0,n:UInt32=4
            try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&key,4,&pid,&n,&me),"隔离回放")
            guard me != 0,!route.uid.isEmpty else{throw Failure("无法隔离回放")}
            tapSpec=CATapDescription(excludingProcesses:[me],deviceUID:route.uid,stream:0)
        } else {tapSpec=CATapDescription(stereoGlobalTapButExcludeProcesses: [])}
        tapSpec.uuid = UUID()
        tapSpec.name = "Undertone"
        tapSpec.muteBehavior = requested ? .mutedWhenTapped:.unmuted
        tapSpec.isPrivate = true
        try check(AudioHardwareCreateProcessTap(tapSpec,&tap),"创建音频采集")
        let format = try property(tap,kAudioTapPropertyFormat,AudioStreamBasicDescription())
        guard format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32,
              (8000...384000).contains(format.mSampleRate) else { throw Failure("当前音频格式不支持") }
        var spec:[String:Any] = [
            kAudioAggregateDeviceNameKey:"Undertone · 音乐触感",
            kAudioAggregateDeviceUIDKey:UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey:true,
            kAudioAggregateDeviceTapAutoStartKey:true,
            kAudioAggregateDeviceTapListKey:[[kAudioSubTapUIDKey:tapSpec.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey:true] as [String:Any]]
        ]
        if requested {
            spec[kAudioAggregateDeviceMainSubDeviceKey]=route.uid
            spec[kAudioAggregateDeviceSubDeviceListKey]=[[kAudioSubDeviceUIDKey:route.uid,kAudioSubDeviceInputChannelsKey:0]]
        }
        try check(AudioHardwareCreateAggregateDevice(spec as CFDictionary,&aggregate),"创建音频设备")
        // Request a small period on our private, tap-only device. No change to hardware outputs.
        var key=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyBufferFrameSize,
                                           mScope:kAudioObjectPropertyScopeGlobal,mElement:0)
        var period:UInt32=128
        if requested {
            guard format.mSampleRate==route.rate,format.mChannelsPerFrame==2,
                  try stereo(kAudioObjectPropertyScopeInput),try stereo(kAudioObjectPropertyScopeOutput),
                  let mix=utRemixCreate(route.rate) else {throw Failure("当前设备不支持双声道混音")}
            remix=mix
        } else {_ = AudioObjectSetPropertyData(aggregate,&key,0,nil,4,&period)}
        let mixer=Int(bitPattern:remix)
        let buffer = utCreate(format.mSampleRate)!
        bus = buffer
        let address = Int(bitPattern: buffer)
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc,aggregate,callback) { _, input, _, output, _ in
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let a = list.first, let raw = a.mData, a.mNumberChannels > 0 else { return }
            let l = raw.assumingMemoryBound(to:Float.self)
            let stride = Int32(a.mNumberChannels)
            let frames = Int32(a.mDataByteSize / (4*a.mNumberChannels))
            if let mix=OpaquePointer(bitPattern:mixer) {
                let out=UnsafeMutableAudioBufferListPointer(output)
                guard list.count==1, stride==2,out.count==1, out[0].mNumberChannels==2,
                      out[0].mDataByteSize==a.mDataByteSize,let dst=out[0].mData else{return}
                let y=dst.assumingMemoryBound(to:Float.self)
                utRemixProcess(mix,l,y,frames)
                utTrace(OpaquePointer(bitPattern:address),y,y+1,2,frames)
            } else {
                let r=stride>1 ? l+1 : list.count>1 && list[1].mDataByteSize>=a.mDataByteSize ?
                    list[1].mData?.assumingMemoryBound(to:Float.self) ?? l:l
                utTrace(OpaquePointer(bitPattern:address),l,r,stride,frames)
            }
            if stride > 1 {
                utAnalyze(OpaquePointer(bitPattern:address),l,l+1,stride,frames)
            } else if list.count>1, let second = list[1].mData {
                utAnalyze(OpaquePointer(bitPattern:address),l,second.assumingMemoryBound(to:Float.self),1,
                          min(frames,Int32(list[1].mDataByteSize/4)))
            } else { utAnalyze(OpaquePointer(bitPattern:address),l,l,1,frames) }
        },"创建音频回调")
        try check(AudioDeviceStart(aggregate,proc),"开始采集")
    }
    func close() {
        if let proc {
            AudioDeviceStop(aggregate,proc)
            AudioDeviceDestroyIOProcID(aggregate,proc)
            callback.sync {}
            self.proc = nil
        }
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate); aggregate=0 }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap=0 }
        if let remix {utRemixDestroy(remix);self.remix=nil}
        if let bus { utDestroy(bus); self.bus=nil }
    }
    deinit { close() }
}
