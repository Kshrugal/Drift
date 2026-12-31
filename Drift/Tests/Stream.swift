import SwiftUI
let prefs = UserDefaults.standard
@main struct StreamTest {
    static func main() {
        let pipe = Pipe()
        let prefix = Data("{\"payload\":{\"title\":\"Demo\",\"playing\":true}}\n".utf8)
        let delta = Data("{\"diff\":true,\"payload\":{\"artist\":\"A\"}}\n".utf8)
        let chunk = Data(repeating:32,count:16384-delta.count)+delta
        DispatchQueue.global().async {
            let f = pipe.fileHandleForWriting
            f.write(Data(repeating:65,count:48000)+Data([10]))
            f.write(prefix.prefix(4))
            f.write(prefix.dropFirst(4))
            for _ in 0..<16384 { f.write(chunk) }
            f.write(Data("bad\npartial".utf8))
            f.closeFile()
        }
        var n = 0, baseline = 0.0
        let stats = Playback.read(pipe.fileHandleForReading,limit:20000) { track in
            n += 1
            precondition(track.title == "Demo" && track.playing && (n == 1 || track.artist == "A"))
            if n == 1000 { baseline = footprint() }
        }
        print("events",stats.events,"skipped",stats.skipped,"growth MiB",footprint()-baseline)
        precondition(n == 16385 && stats.skipped == 1 && footprint()-baseline < 4)
    }
}
func footprint() -> Double {
    var info = task_vm_info_data_t()
    var n = mach_msg_type_number_t(MemoryLayout.size(ofValue:info)/4)
    let status = withUnsafeMutablePointer(to:&info) {
        $0.withMemoryRebound(to:integer_t.self,capacity:Int(n)){task_info(mach_task_self_,task_flavor_t(TASK_VM_INFO),$0,&n)}
    }
    precondition(status == KERN_SUCCESS)
    return Double(info.phys_footprint)/1048576
}
