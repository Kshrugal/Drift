import SwiftUI
import Quartz

struct FilePreview:NSViewRepresentable {
    let url:URL
    func makeNSView(context:Context)->QLPreviewView {
        let view = QLPreviewView(frame:.zero,style:.normal)!
        view.autostarts = false
        view.previewItem = url as NSURL
        return view
    }
    func updateNSView(_ view:QLPreviewView,context:Context) {
        if view.previewItem?.previewItemURL != url { view.previewItem = url as NSURL }
    }
    static func dismantleNSView(_ view:QLPreviewView,coordinator:()) {
        view.previewItem = nil
        view.close()
    }
}
enum ResultAction:String,Identifiable {
    case open = "Open", quick = "Quick Look", reveal = "Show in Finder", copy = "Copy path", pin = "Pin to bar", unpin = "Unpin from bar", title = "Copy title"
    var id:String { rawValue }
    var symbol:String {
        switch self {
        case .open:return "return"
        case .quick:return "eye"
        case .reveal:return "folder"
        case .copy,.title:return "doc.on.doc"
        case .pin:return "pin"
        case .unpin:return "pin.slash"
        }
    }
}
extension Hit {
    var canPreview:Bool { symbol == "doc" && url?.isFileURL == true }
    var verb:String {
        switch symbol {
        case "equal":return "Copy result"
        case "checklist":return "Add task"
        case "timer":return "Start timer"
        case "globe":return "Search web"
        default:return "Open"
        }
    }
    func commands(_ pins:[String])->[ResultAction] {
        var commands:[ResultAction] = [.open]
        if canPreview { commands.append(.quick) }
        if url != nil { commands += [.reveal,.copy] }
        if let app { commands.append(pins.contains(app.id) ? .unpin : .pin) }
        if url == nil && symbol != "equal" { commands.append(.title) }
        return commands
    }
}

struct KeyboardSearch:View {
    @ObservedObject var m:Model
    var body:some View {
        Results(m:m,standalone:true)
            .padding(.horizontal,16).padding(.vertical,14)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .glass(25).padding(16).driftSurface(m.skin)
    }
}
extension Controller {
    static func searchFrame(in area:CGRect)->CGRect {
        let width = min(650,area.width-16)
        let height = min(454,area.height-20)
        let y = min(area.maxY-height-8,area.midY-height/2+area.height*0.065)
        return CGRect(x:round(area.midX-width/2),y:round(y),width:width,height:height)
    }
    func currentSearchFrame()->CGRect {
        let screens = NSScreen.screens
        let screen = screens.first { $0.frame == searchDisplay } ?? screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? screens.first
        if let screen { searchDisplay = screen.frame }
        return Self.searchFrame(in:screen?.visibleFrame ?? workBounds)
    }
}
extension Notification.Name {
    static let resultKey = Notification.Name("DriftResultKey")
}
