import SwiftUI
import ScreenCaptureKit

extension Controller {
    func observeSessions() {
        let d = DistributedNotificationCenter.default()
        d.addObserver(self,selector:#selector(lockScreen),name:.init("com.apple.screenIsLocked"),object:nil)
        d.addObserver(self,selector:#selector(unlockScreen),name:.init("com.apple.screenIsUnlocked"),object:nil)
        let n = workspace.notificationCenter
        n.addObserver(self,selector:#selector(away),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        n.addObserver(self,selector:#selector(back),name:NSWorkspace.sessionDidBecomeActiveNotification,object:nil)
        n.addObserver(self,selector:#selector(asleep),name:NSWorkspace.willSleepNotification,object:nil)
        n.addObserver(self,selector:#selector(awake),name:NSWorkspace.didWakeNotification,object:nil)
    }
    @objc func away() { setShield("session",true) }
    @objc func back() { setShield("session",false) }
    @objc func asleep() { setShield("sleep",true) }
    @objc func awake() { setShield("sleep",false) }
    @objc func lockScreen() { setShield("lock",true) }
    @objc func unlockScreen() { setShield("lock",false) }
    @objc func presentation() { setShield("presentation",!shields.contains("presentation")) }
    func setShield(_ reason:String,_ on:Bool) {
        if on { shields.insert(reason) } else { shields.remove(reason) }
        if on && reason != "presentation" && !prefs.bool(forKey:"keepLocked") { m.shelf.clear() }
        let active = !shields.isEmpty
        if active != m.shielded {
            m.close()
            endPreview()
            m.shielded = active
            m.shelf.suspend(active)
            if active { notch?.stop(); notch = nil }
            else if !Session.safe { syncNotch() }
            m.objectWillChange.send()
            layout()
        }
        setupSampling()
        status.button?.image = NSImage(systemSymbolName:active ? "eye.slash" : "water.waves",accessibilityDescription:active ? "Drift private" : "Drift")
        menu()
    }
}
struct AccessSettings:View {
    @ObservedObject var m:Model
    @ObservedObject var shelf:Shelf
    let c:Controller
    @AppStorage("expireClips",store:prefs) var expire = false
    @AppStorage("keepLocked",store:prefs) var keep = false
    @AppStorage("noRecent",store:prefs) var forget = false
    @AppStorage("volatileTasks",store:prefs) var volatile = false
    @AppStorage("lyricsAllowed",store:prefs) var lyrics = false
    @AppStorage("noMedia",store:prefs) var disabled = false
    @AppStorage("noBattery",store:prefs) var noBattery = false
    @State private var skip = prefs.stringArray(forKey:"skipSources") ?? []
    @State private var excluded = prefs.stringArray(forKey:"excludedScopes") ?? []
    var body:some View {
        Form {
            Section("Presentation") {
                Toggle("Hide private content and pause capture",isOn:Binding(get:{c.shields.contains("presentation")},set:{c.setShield("presentation",$0)}))
                Text("Hides media, tasks, file results and window previews. Stops clipboard sampling.").font(.caption)
            }
            Section("Clipboard") {
                Toggle("Keep recent copies in memory",isOn:Binding(get:{shelf.enabled},set:{ shelf.configure($0) }))
                Text("Up to 25 entries or 12 MB until quit. Unmarked passwords may appear.").font(.caption)
                if shelf.enabled {
                    Toggle("Clear when locked or asleep",isOn:$keep.inverted)
                    Toggle("Expire copies after 15 minutes",isOn:$expire).onChange(of:expire) { shelf.expire() }
                    DisclosureGroup("Skip marked copies from apps") {
                        Text("Only works when an app includes a source identifier. Unmarked copies may still appear.").font(.caption)
                        ForEach(skip,id:\.self) { id in
                            HStack { Text(id).lineLimit(1); Spacer(); Button("Remove") { skip.removeAll { $0 == id }; prefs.set(skip,forKey:"skipSources") } }
                        }
                        Button("Choose app…") {
                            let dialog = NSOpenPanel()
                            dialog.allowedContentTypes = [.applicationBundle]
                            if dialog.runModal() == .OK, let url = dialog.url, let id = Bundle(url:url)?.bundleIdentifier, !skip.contains(id) {
                                skip.append(id)
                                prefs.set(skip,forKey:"skipSources")
                            }
                        }
                    }
                    HStack {
                        Button(shelf.paused ? "Resume" : "Pause 15 min") { shelf.pause(!shelf.paused) }
                        Button("Clear history") { shelf.clear() }
                    }
                }
            }
            Section("Local data") {
                Toggle("Remember recent apps",isOn:$forget.inverted).onChange(of:forget) { if forget { prefs.removeObject(forKey:"recentApps") } }
                Button("Clear recent apps") { prefs.removeObject(forKey:"recentApps") }
                Toggle("Keep tasks between launches",isOn:$volatile.inverted).onChange(of:volatile) { m.saveTasks() }
                Button("Clear completed tasks") { m.tasks.removeAll { $0.done } }
                Text("Include in file search").font(.headline)
                ForEach(FileLookup.folders,id:\.self) { folder in
                    Toggle(folder,isOn:Binding(get:{!excluded.contains(folder)},set:{ on in
                        excluded.removeAll { $0 == folder }
                        if !on { excluded.append(folder) }
                        prefs.set(excluded,forKey:"excludedScopes")
                    }))
                }
            }
            Section("Playback") {
                Toggle("Listen for Now Playing",isOn:$disabled.inverted).onChange(of:disabled) {
                    if disabled { m.player.stop() } else if !Session.safe && !Session.testing { m.player.reconnect() }
                }
                Toggle("Online lyrics",isOn:$lyrics).onChange(of:lyrics) { if !lyrics { c.notch?.layout.lines = false } }
                Text("When you open lyrics, Drift sends the title and artist to LRCLIB.").font(.caption)
                Toggle("Bluetooth headphone battery details",isOn:$noBattery.inverted)
                Text("Requires Bluetooth access on supported devices. Volume works without battery details.").font(.caption)
            }
            Section("macOS access") {
                LabeledContent("Accessibility · raise windows",value:AXIsProcessTrusted() ? "Allowed" : "Apps only")
                LabeledContent("Screen Recording · window previews",value:CGPreflightScreenCaptureAccess() ? "Allowed" : "Titles only")
                Button("Open Privacy & Security") { workspace.open(URL(string:"x-apple.systempreferences:com.apple.preference.security")!) }
            }
        }.formStyle(.grouped)
    }
}
extension Binding where Value == Bool {
    var inverted:Binding<Bool> { Binding(get:{!wrappedValue},set:{wrappedValue = !$0}) }
}
