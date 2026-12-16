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
    mutating func input(dx: Double, dy: Double, time: Double, began: Bool, precise: Bool) -> GestureAction? {
        if began || time-last > 0.25 { self = GestureFilter() }
        last = time
        x += dx
        y += dy
        if horizontal == nil {
            guard max(abs(x),abs(y)) >= (precise ? 6 : 1) else { return nil }
            horizontal = abs(x) > abs(y)
        }
        if horizontal == true {
            guard precise, !fired, abs(x) >= 48 else { return nil }
            fired = true
            return .skip(x < 0 ? 4 : 5)
        }
        let notch = precise ? 12.0 : 1.0
        let steps = Int(y/notch)
        guard steps != 0 else { return nil }
        y -= Double(steps)*notch
        return .volume(min(3,max(-3,steps)))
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
    var onPods: ((String,String) -> Void)?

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

    func adjust(_ steps: Int, demo: Bool) -> Int? {
        if demo {
            previewLevel = min(100,max(0,previewLevel+steps*3))
            return previewLevel
        }
        guard let id = device else { return nil }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume,kAudioDevicePropertyVolumeScalar] {
            guard let level = read(id,selector,Float32(0),output: true), level.isFinite else { continue }
            var key = AudioObjectPropertyAddress(mSelector: selector,mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
            var writable: DarwinBoolean = false
            guard AudioObjectIsPropertySettable(id,&key,&writable) == noErr, writable.boolValue else { continue }
            var next = min(1,max(0,level + Float32(steps)*0.03))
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
        previous = next
        pending?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.report() }
        pending = task
        DispatchQueue.main.asyncAfter(deadline: .now()+0.85,execute: task)
    }
    func report(manual: Bool = false) {
        guard let id = device,
              let transport = read(id,kAudioDevicePropertyTransportType,UInt32(0)),
              [kAudioDeviceTransportTypeBluetooth,kAudioDeviceTransportTypeBluetoothLE].contains(transport),
              let raw = read(id,kAudioObjectPropertyName,Optional<Unmanaged<CFString>>.none) ?? nil else {
            if manual { onPods?("AirPods","Select AirPods as the sound output") }
            return
        }
        let name = raw.takeRetainedValue() as String
        let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        let match = devices.first { $0.isConnected() && $0.name == name }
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
        if values.isEmpty,let n = level("Combined") ?? level("Single") { values.append("\(n)%") }
        if let charge = level("Case") { values.append("Case \(charge)%") }
        if manual || name.localizedCaseInsensitiveContains("airpods") || !values.isEmpty {
            onPods?(name, values.isEmpty ? "Connected · Battery unavailable" : values.joined(separator:"   "))
        }
    }
}

enum Notice: Equatable {
    case volume(Int?)
    case pods(String,String)
}
