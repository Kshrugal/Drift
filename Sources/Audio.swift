import AppKit
import AudioToolbox
import CoreAudio
import IOBluetooth

enum GestureAction: Equatable {
    case skip(Int), volume(Int)
}

struct GestureFilter {
    private var x = 0.0, y = 0.0, last = -1.0
    private var horizontal: Bool?
    private var fired = false
    mutating func input(dx: Double, dy: Double, time: Double, began: Bool, precise: Bool, fine: Bool = false) -> GestureAction? {
        if began || time-last > 0.25 { self = GestureFilter() }
        last = time
        x += dx
        y += dy
        if horizontal == nil {
            guard max(abs(x),abs(y)) >= (precise ? 4 : 1) else { return nil }
            horizontal = abs(x) > abs(y)
        }
        if horizontal == true {
            guard precise, !fired, abs(x) >= 48 else { return nil }
            fired = true
            return .skip(x < 0 ? 4 : 5)
        }
        let notch = precise ? (fine ? 12.0 : 4.0) : 1.0
        let steps = Int(y/notch)
        guard steps != 0 else { return nil }
        y -= Double(steps)*notch
        return .volume(min(fine ? 1 : 4,max(fine ? -1 : -4,steps)))
    }
}

final class AudioOutput {
    private let system = AudioObjectID(kAudioObjectSystemObject)
    private var route = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,mElement: kAudioObjectPropertyElementMain)
    private var listener: AudioObjectPropertyListenerBlock?
    private var pending: DispatchWorkItem?
    private var previous: AudioDeviceID?
    private var previewLevel = 50
    var onOutput: ((Notice) -> Void)?
    private let worker = DispatchQueue(label:"Cadence.volume",qos:.userInteractive)
    private var busy = false
    private var accumulated = 0
    private var generation = 0

    // Keep at most one Core Audio write in flight, coalescing motion on slow USB drivers.
    func change(_ steps:Int, demo:Bool, reply:@escaping (Int?) -> Void) {
        if demo {
            previewLevel = min(100,max(0,previewLevel+steps))
            reply(previewLevel)
            return
        }
        accumulated = max(-5,min(5,accumulated+steps))
        guard !busy, accumulated != 0 else { return }
        let amount = accumulated
        accumulated = 0
        let current = generation
        let target = previous
        busy = true
        worker.async {
            let result = target.flatMap { self.adjust(amount,id:$0) }
            DispatchQueue.main.async {
                self.busy = false
                if current == self.generation { reply(result) }
                if self.accumulated != 0 { self.change(0,demo:false,reply:reply) }
            }
        }
    }

    private func read<T>(_ device: AudioDeviceID,_ selector: AudioObjectPropertySelector,
                         _ initial: T, output: Bool = false) -> T? {
        var key = AudioObjectPropertyAddress(mSelector: selector,
            mScope: output ? kAudioDevicePropertyScopeOutput : kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutableBytes(of: &value) {
            AudioObjectGetPropertyData(device,&key,0,nil,&size,$0.baseAddress!)
        }
        return status == noErr ? value : nil
    }
    private var device: AudioDeviceID? { read(system,route.mSelector,AudioDeviceID(0)) }

    private func adjust(_ steps:Int,id:AudioDeviceID) -> Int? {
        guard device == id else { return nil }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume,kAudioDevicePropertyVolumeScalar] {
            guard let level = read(id,selector,Float32(0),output: true), level.isFinite else { continue }
            var key = AudioObjectPropertyAddress(mSelector: selector,mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
            var writable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(id,&key,&writable) == noErr, writable.boolValue else { continue }
            var next = min(1,max(0,level + Float32(steps)*0.01))
            if AudioObjectSetPropertyData(id,&key,0,nil,4,&next) == noErr {
                return Int((next*100).rounded())
            }
        }
        return nil
    }

    func start() {
        previous = device
        let callback: AudioObjectPropertyListenerBlock = { [weak self] _,_ in self?.changed() }
        listener = callback
        AudioObjectAddPropertyListenerBlock(system,&route,.main,callback)
    }
    func stop() {
        pending?.cancel()
        if let listener { AudioObjectRemovePropertyListenerBlock(system,&route,.main,listener) }
    }
    private func changed() {
        let next = device
        guard next != previous else { return }
        generation += 1
        accumulated = 0
        previous = next
        pending?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.report() }
        pending = task
        DispatchQueue.main.asyncAfter(deadline: .now()+0.32,execute: task)
    }
    static func matches(_ a:String,_ b:String) -> Bool {
        func normalized(_ value:String) -> String {
            value.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        let key = normalized(a)
        return !key.isEmpty && key == normalized(b)
    }

    static func rateLabel(_ rate:Double) -> String {
        guard rate.isFinite, rate > 0 else { return "" }
        return String(format:rate.truncatingRemainder(dividingBy:1000) == 0 ? "%.0f kHz" : "%.1f kHz",rate/1000)
    }

    func report(manual: Bool = false) {
        guard let id = device, id != 0 else {
            if manual { onOutput?(.output("speaker.slash","No output selected","")) }
            return
        }
        func string(_ selector: AudioObjectPropertySelector) -> String {
            guard let raw = read(id,selector,Optional<Unmanaged<CFString>>.none) ?? nil else { return "" }
            return raw.takeRetainedValue() as String
        }
        let transport = read(id,kAudioDevicePropertyTransportType,UInt32(0)) ?? 0
        let rate = Self.rateLabel(read(id,kAudioDevicePropertyNominalSampleRate,0.0) ?? 0)
        let label = string(kAudioObjectPropertyName)
        let name = label.isEmpty ? "Audio output" : label
        let bluetooth = [kAudioDeviceTransportTypeBluetooth,kAudioDeviceTransportTypeBluetoothLE].contains(transport)
        guard bluetooth else {
            let usb = transport == kAudioDeviceTransportTypeUSB
            let icon = usb ? "cable.connector" : "hifispeaker.fill"
            let details = [usb ? "USB" : "",rate].filter { !$0.isEmpty }.joined(separator:" · ")
            onOutput?(.output(icon,name,details))
            return
        }
        let uid = string(kAudioDevicePropertyDeviceUID).lowercased().filter(\.isHexDigit)
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter { $0.isConnected() }
        let byAddress = devices.first { device in
            let address = (device.addressString ?? "").lowercased().filter(\.isHexDigit)
            return address.count == 12 && uid.contains(address)
        }
        let named = devices.filter { Self.matches($0.name ?? "",name) }
        let match = byAddress ?? (named.count == 1 ? named.first : nil)
        func level(_ suffix: String) -> Int? {
            let key = "batteryPercent"+suffix
            guard let match,match.responds(to: NSSelectorFromString(key)),
                  let value = match.value(forKey:key) as? NSNumber else { return nil }
            let n = value.intValue & 127
            return (1...100).contains(n) ? n : nil
        }
        var values = [String]()
        if let left = level("Left") { values.append("L \(left)%") }
        if let right = level("Right") { values.append("R \(right)%") }
        if values.isEmpty,let n = level("Combined") ?? level("Single") ?? level("") { values.append("\(n)%") }
        if let charge = level("Case") { values.append("Case \(charge)%") }
        let icon = name.localizedCaseInsensitiveContains("airpods") ? "airpodspro" : "headphones"
        if values.isEmpty { values = ["Bluetooth",rate].filter { !$0.isEmpty } }
        onOutput?(.output(icon,name,values.joined(separator:"   ")))
    }
}

enum Notice: Equatable {
    case volume(Int?)
    case output(String,String,String)
}
