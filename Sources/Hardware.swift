import SwiftUI
import IOKit.ps

func chipName() -> String {
    var bytes = [CChar](repeating:0,count:128)
    var size = bytes.count
    return sysctlbyname("machdep.cpu.brand_string",&bytes,&size,nil,0) == 0 ? String(cString:bytes) : "Mac"
}
func coreCount(_ level:Int) -> Int {
    var count:Int32 = 0
    var size = MemoryLayout.size(ofValue:count)
    sysctlbyname("hw.perflevel\(level).physicalcpu",&count,&size,nil,0)
    return Int(count)
}
private func pressureLevel()->Int {
    var raw:Int32 = 0, size = MemoryLayout<Int32>.size
    guard sysctlbyname("kern.memorystatus_vm_pressure_level",&raw,&size,nil,0) == 0 else { return 0 }
    return Int(raw)
}
struct Hardware {
    static let chip = chipName()
    static let cores = ProcessInfo.processInfo.processorCount
    static let performance = coreCount(0)
    static let efficiency = coreCount(1)
    static let total = Double(ProcessInfo.processInfo.physicalMemory)/1073741824
    var used:Double = 0
    var compressed:Double = 0
    var swap:Double = 0
    var disk = ""
    var power = ""
    var uptime = ""
    var history:[Int] = []
    var swapTrend = ""
    var lastDetail:Date?
    var lastSample:Date?
    var pressure = ""
    var percent:Int { Int((used*100/Self.total).rounded()) }
    mutating func sample(cpu:Int,details:Bool) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue:stats)/4)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_,host) }
        let status = withUnsafeMutablePointer(to:&stats) { p in
            p.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
                host_statistics64(host,HOST_VM_INFO64,$0,&count)
            }
        }
        if status == KERN_SUCCESS {
            let unit = Double(getpagesize())/1073741824
            compressed = Double(stats.compressor_page_count)*unit
            used = min(Self.total,compressed + max(0,Double(stats.internal_page_count)+Double(stats.wire_count)-Double(stats.purgeable_count))*unit)
        }
        if let lastSample, Date().timeIntervalSince(lastSample) > 10 { history.removeAll() }
        lastSample = Date()
        history = Array((history+[cpu]).suffix(24))
        guard details else { return }
        pressure = [1:"Normal",2:"Elevated",4:"Critical"][pressureLevel()] ?? "Unavailable"
        let previous = swap
        var info = xsw_usage()
        var size = MemoryLayout.size(ofValue:info)
        if sysctlbyname("vm.swapusage",&info,&size,nil,0) == 0 { swap = Double(info.xsu_used)/1073741824 }
        if let lastDetail, Date().timeIntervalSince(lastDetail) < 300 { swapTrend = abs(swap-previous) < 0.02 ? " · steady" : (swap > previous ? " ↑" : " ↓") }
        else { swapTrend = "" }
        lastDetail = Date()
        if let free = try? FileManager.default.attributesOfFileSystem(forPath:NSHomeDirectory())[.systemFreeSize] as? NSNumber {
            disk = ByteCountFormatter.string(fromByteCount:free.int64Value,countStyle:.file)
        }
        let mins = Int(ProcessInfo.processInfo.systemUptime)/60
        uptime = "\(mins/1440)d \(mins/60%24)h \(mins%60)m"
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let d = IOPSGetPowerSourceDescription(blob,source)?.takeUnretainedValue() as? [String:Any],
                      let level = d["Current Capacity"] as? Int else { continue }
                power = "\(level)% · " + ((d["Is Charging"] as? Bool == true) ? "Charging" : (d["Power Source State"] as? String ?? "Battery"))
                break
            }
        }
    }
}
struct Gauges:View {
    @ObservedObject var m:Model
    var body:some View {
        HStack(spacing:12) {
            if !prefs.bool(forKey:"noCPU") { gauge("CPU",m.cpu,m.skin.accent.color) }
            if !prefs.bool(forKey:"noRAM") { gauge("RAM",m.hardware.percent,.cyan) }
        }.padding(.horizontal,13).frame(height:46).glass(23)
    }
    func gauge(_ label:String,_ value:Int,_ color:Color) -> some View {
        HStack(spacing:7) {
            ZStack {
                Circle().stroke(.primary.opacity(0.18),lineWidth:3)
                Circle().trim(from:0,to:CGFloat(value)/100).stroke(color,style:StrokeStyle(lineWidth:3,lineCap:.round)).rotationEffect(.degrees(-90)).animation(motion ? .easeOut(duration:0.25) : nil,value:value)
            }.frame(width:18,height:18)
            VStack(alignment:.leading,spacing:1) {
                Text(label).font(.system(size:9,weight:.semibold)).foregroundStyle(.primary.opacity(0.85))
                Text("\(value)%").font(.system(size:12,weight:.semibold)).monospacedDigit()
            }.frame(width:36,alignment:.leading)
        }
    }
}
struct HardwareCard:View {
    var mint:Color { m.skin.accent.color }
    @ObservedObject var m:Model
    var body:some View {
        let h = m.hardware
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Image(systemName:"cpu").font(.title).foregroundStyle(mint)
                VStack(alignment:.leading,spacing:3) {
                    Text(Hardware.chip).font(.title3.bold())
                    Text("\(Hardware.cores) cores  ·  \(Hardware.performance) performance  ·  \(Hardware.efficiency) efficiency").font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                Text("CPU").bold()
                Spacer()
                HStack(alignment:.bottom,spacing:3) {
                    ForEach(0..<24,id:\.self) { i in
                        let index = h.history.count-24+i
                        Capsule().fill(index < 0 ? .primary.opacity(0.16) : mint).frame(width:4,height:index < 0 ? 3 : 3+CGFloat(h.history[index])*0.26)
                    }
                }.frame(height:30,alignment:.bottom)
                Text("\(m.cpu)%").monospacedDigit().frame(width:42,alignment:.trailing)
            }
            HStack {
                Text("Unified memory · estimate").bold()
                Spacer()
                Text(String(format:"%.1f / %.0f GB",h.used,Hardware.total)).monospacedDigit()
            }
            ProgressView(value:h.used,total:Hardware.total).tint(.cyan)
            Text(String(format:"%.1f GB compressed   ·   %.1f GB swap",h.compressed,h.swap)+h.swapTrend).font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack {
                Text("Memory pressure · "+h.pressure)
                Spacer()
                if let date = h.lastDetail { Text(date,style:.relative) }
            }.font(.caption).foregroundStyle(.secondary)
            row("internaldrive","Free storage",h.disk)
            if !h.power.isEmpty { row("battery.75percent","Battery",h.power) }
            row("clock","Uptime",h.uptime)
            Button("Open Activity Monitor") { m.openMonitor() }.buttonStyle(.plain).foregroundStyle(mint)
        }.padding(18).frame(width:322).glass(22)
    }
    func row(_ icon:String,_ title:String,_ value:String) -> some View {
        HStack { Image(systemName:icon).frame(width:18).foregroundStyle(.secondary); Text(title); Spacer(); Text(value).foregroundStyle(.secondary) }
    }
}
extension Model {
    func openMonitor() {
        pulse(.generic)
        close()
        workspace.open(URL(fileURLWithPath:"/System/Applications/Utilities/Activity Monitor.app"))
    }
    func sample(_ details:Bool = false) {
        cpu = meter.read()
        if details || !prefs.bool(forKey:"noRAM") { hardware.sample(cpu:cpu,details:details) }
    }
}
