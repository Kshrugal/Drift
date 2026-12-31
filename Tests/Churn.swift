import SwiftUI
let prefs = UserDefaults.standard
@main struct ChurnTest {
    static func main() {
        let pipe = Pipe()
        let file = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let art = file.base64EncodedString()
        let first = Data(("{\"payload\":{\"title\":\"Test\",\"artworkData\":\""+art+"\"}}\n").utf8)
        let update = Data("{\"diff\":true,\"payload\":{\"album\":\"Test\"}}\n".utf8)
        let remove = Data("{\"diff\":true,\"payload\":{\"artworkData\":null}}\n".utf8)
        let cycle = first+update+remove
        DispatchQueue.global().async {
            for _ in 0..<5000 { pipe.fileHandleForWriting.write(cycle) }
            pipe.fileHandleForWriting.closeFile()
        }
        DispatchQueue.global().async {
            var n = 0, base = 0.0
            let stats = Playback.read(pipe.fileHandleForReading) { t in
                precondition((t.cover != nil) == (n % 3 != 2))
                precondition((n % 3 == 0) == t.album.isEmpty)
                n += 1
                if n == 3000 { base = footprint() }
            }
            print("artwork events",stats.events,"growth MiB",footprint()-base)
            precondition(n == 15000 && footprint()-base < 5)
            exit(0)
        }
        dispatchMain()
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
