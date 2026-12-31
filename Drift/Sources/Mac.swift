import SwiftUI
struct MacLinks:View {
    let close:()->Void
    let destinations = [
        ("Downloads","arrow.down.circle",NSHomeDirectory()+"/Downloads"),
        ("AirDrop","airplayaudio","/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app"),
        ("Mission Control","rectangle.3.group","/System/Applications/Mission Control.app"),
        ("System Settings","gearshape","/System/Applications/System Settings.app")
    ]
    var body:some View {
        HStack {
            ForEach(destinations,id:\.0) { label,icon,path in
                Button { close(); pulse(); workspace.open(URL(fileURLWithPath:path)) } label: {
                    Label(label,systemImage:icon).font(.system(size:12,weight:.medium)).lineLimit(1)
                }
                if label != "System Settings" { Spacer() }
            }
        }.buttonStyle(Bounce()).foregroundStyle(.secondary)
    }
}
extension Model {
    func movePin(_ url:URL,before target:Entry?) -> Bool {
        guard url.isFileURL,url.pathExtension == "app",Bundle(url:url)?.executableURL != nil else { return false }
        if url.path == target?.id { return false }
        var list = pins.filter { $0 != url.path }
        let pos = target.flatMap { list.firstIndex(of:$0.id) } ?? list.endIndex
        list.insert(url.path,at:pos)
        pins = list
        pulse(.levelChange)
        return true
    }
}
