import SwiftUI
import ServiceManagement

struct Health:View {
    let c:Controller
    @ObservedObject var player:Playback
    @State private var startup = SMAppService.mainApp.status == .enabled
    @State private var notice = ""
    @State private var reviewing = false
    var rows:[(String,String)] {
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "development"
        return [
            ("Drift",version + (Session.safe ? " · Safe mode" : "")),
            ("macOS",ProcessInfo.processInfo.operatingSystemVersionString),
            ("Search",c.searchShortcut),
            ("Dock",Dock.active ? Dock.guardProcess?.isRunning == true ? "Guarded" : "Recovery pending" : "Apple"),
            ("Spotlight",c.m.spaceActive ? SpotlightKey.pending ? "Guarded" : "Shortcut registered" : SpotlightKey.pending ? "Check recovery" : "Released"),
            ("Playback",Session.safe || prefs.bool(forKey:"noMedia") ? "Disabled" : player.offline ? "Unavailable" : "Listening"),
            ("Island",c.notch == nil ? "Off" : "On"),
            ("Shortcut conflicts",c.failed.isEmpty ? "None" : c.failed.joined(separator:", "))
        ]
    }
    var body:some View {
        Form {
            Section("Local diagnostics") {
                ForEach(rows,id:\.0) { label,value in LabeledContent(label,value:value) }
                if reviewing {
                    Text(rows.map { $0.0+" · "+$0.1 }.joined(separator:"\n")).textSelection(.enabled).font(.caption.monospaced())
                    Text("Select text to copy. Nothing is sent automatically.").font(.caption)
                }
                HStack {
                    Button(reviewing ? "Hide report" : "Review report") { reviewing.toggle() }
                    Button("Retry playback") { player.reconnect() }.disabled(Session.safe || Session.testing || prefs.bool(forKey:"noMedia"))
                }
            }
            Section("Startup & recovery") {
                Toggle("Open at login",isOn:Binding(get:{startup},set:{ on in
                    Task {
                        do {
                            if on { try SMAppService.mainApp.register() } else { try await SMAppService.mainApp.unregister() }
                            startup = SMAppService.mainApp.status == .enabled
                            notice = SMAppService.mainApp.status == .requiresApproval ? "Allow Drift in Login Items." : ""
                        } catch { notice = "Couldn’t update Login Items. Install Drift in Applications and try again." }
                    }
                })).disabled(Session.testing)
                Text("Login launch leaves the Apple Dock in place. Safe mode skips media, previews, clipboard sampling and ⌘Space.").font(.caption)
                if !notice.isEmpty { Text(notice).foregroundStyle(.orange) }
                HStack {
                    Button("Restore macOS controls…") { c.restoreControls() }
                    Button(Session.safe ? "Restart normally…" : "Restart in safe mode…") { c.restart() }
                }.disabled(Session.testing)
            }
        }.formStyle(.grouped)
    }
}
extension Controller {
    func restart() {
        let a = NSAlert()
        a.messageText = "Restart Drift?"
        a.informativeText = "This restores the Dock and clears temporary files from the shelf and clipboard history. Original files are untouched."
        a.addButton(withTitle:"Restart")
        a.addButton(withTitle:"Cancel")
        guard a.runModal() == .alertFirstButtonReturn, let url = Bundle.main.executableURL else { return }
        let proc = Process(), pipe = Pipe()
        proc.executableURL = url
        proc.arguments = ["--after-quit"] + (Session.safe ? [] : ["--safe-mode"])
        proc.standardInput = pipe
        do { try proc.run(); restartPipe = pipe; quit() } catch { NSApp.presentError(error) }
    }
}
