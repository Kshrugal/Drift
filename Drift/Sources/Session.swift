import Cocoa
import Carbon

enum Session {
    static let safe = CommandLine.arguments.contains("--safe-mode")
    #if DEBUG
    static let testing = CommandLine.arguments.contains("--smoke")
    #else
    static let testing = false
    #endif
    @MainActor private static var descriptor:Int32 = -1
    @MainActor static func claim() -> Bool {
        #if DEBUG
        return true
        #else
        guard let dir = try? FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true) else { return false }
        descriptor = open(dir.appendingPathComponent("local.drift.desktop.lock").path,O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0o600)
        guard descriptor >= 0 else { return false }
        if CommandLine.arguments.contains("--after-quit") {
            for _ in 0..<40 {
                if flock(descriptor,LOCK_EX|LOCK_NB) == 0 { return true }
                usleep(50000)
            }
        }
        guard flock(descriptor,LOCK_EX|LOCK_NB) == 0 else {
            DistributedNotificationCenter.default().postNotificationName(.init("local.drift.show"),object:nil,userInfo:nil,deliverImmediately:true)
            return false
        }
        return true
        #endif
    }
    static func migrate() {
        for (key,range) in ["appLimit":1.0...30.0, "refreshSeconds":1.0...5.0, "hintDelay":0.0...2.0, "hideDelay":0.0...3.0,"islandScale":0.0...1.16] {
            if prefs.object(forKey:key) != nil && !range.contains(prefs.double(forKey:key)) { prefs.removeObject(forKey:key) }
        }
        guard prefs.integer(forKey:"schema") < 1 else { return }
        let returning = ["barStyle","islandEnabled","pins","originalDockSettings","importedCadence","stay","tasks","history"].contains { prefs.object(forKey:$0) != nil }
        if prefs.object(forKey:"useAppleSearch") == nil { prefs.set(!returning,forKey:"useAppleSearch") }
        prefs.set(1,forKey:"schema")
    }
}
extension Controller {
    @objc func reopenDrift() { showFor(seconds:4) }
    @objc func restoreControls() {
        prefs.set(true,forKey:"useAppleSearch")
        configureSpace()
        let ok = Dock.restore()
        menu()
        let alert = NSAlert()
        alert.messageText = ok && !SpotlightKey.pending ? "Drift released macOS controls" : "Recovery needs attention"
        alert.informativeText = (ok ? "Dock preferences restored or left unchanged." : "Retry Restore Apple Dock from the wave menu.") + (SpotlightKey.pending ? " Check Spotlight in Keyboard Shortcuts and retry." : " Drift has released ⌘Space.")
        alert.runModal()
    }
    var searchShortcut:String {
        if m.spaceActive { return "⌘Space" }
        if failed.contains("Launch") { return "Menu only" }
        return prefs.bool(forKey:"alternateKey") ? "⌃⇧Space" : "⌃⌥Space"
    }
    func rebind() {
        for key in keys { UnregisterEventHotKey(key) }
        keys.removeAll()
        failed.removeAll { $0 != "⌘Space" }
        register()
        menu()
    }
}
