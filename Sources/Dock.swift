import Cocoa

// Store only the two modified keys. An absent value must remain absent.
@MainActor enum Dock {
    #if DEBUG
    static let domain = "local.drift.test.dock" as CFString
    #else
    static let domain = "com.apple.dock" as CFString
    #endif
    static let values: [String:NSNumber] = ["autohide":true,"autohide-delay":86400.0]
    static let backup = "originalDockSettings"
    static var guardProcess: Process?
    static var channel: Pipe?
    static var active: Bool { prefs.data(forKey:backup) != nil }
    static func snapshot() -> [String:NSNumber] {
        CFPreferencesAppSynchronize(domain)
        return Dictionary(uniqueKeysWithValues:values.keys.compactMap { key -> (String,NSNumber)? in
                guard let n = CFPreferencesCopyValue(key as CFString,domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost) as? NSNumber else { return nil }
                return (key,n)
            })
    }
    static func apply(_ settings:[String:NSNumber]) -> Bool {
        for key in values.keys {
            CFPreferencesSetValue(key as CFString,settings[key],domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost)
        }
        guard CFPreferencesSynchronize(domain,kCFPreferencesCurrentUser,kCFPreferencesAnyHost), snapshot() == settings else { return false }
        #if DEBUG
        return true
        #else
        let restart = Process()
        restart.executableURL = URL(fileURLWithPath:"/usr/bin/killall")
        restart.arguments = ["-u",NSUserName(),"Dock"]
        do { try restart.run(); return true }
        catch { return false }
        #endif
    }
    static func enable() -> Bool {
        guard !active, let data = try? PropertyListSerialization.data(fromPropertyList:snapshot(),format:.binary,options:0) else { return false }
        let owner = UUID().uuidString
        prefs.set(owner,forKey:"dockOwner")
        prefs.set(data,forKey:backup)
        guard prefs.synchronize() else { prefs.removeObject(forKey:backup); return false }
        let proc = Process(), pipe = Pipe()
        proc.executableURL = Bundle.main.executableURL
        proc.arguments = ["--dock-guard",owner]
        proc.standardInput = pipe
        do { try proc.run() } catch { prefs.removeObject(forKey:backup); return false }
        #if !DEBUG
        proc.terminationHandler = { _ in
            DispatchQueue.main.async {
                guard prefs.string(forKey:"dockOwner") == owner, active else { return }
                _ = restore()
                (NSApp.delegate as? Controller)?.menu()
            }
        }
        #endif
        guardProcess = proc
        channel = pipe
        if apply(values) { return true }
        _ = restore()
        return false
    }
    static func restore() -> Bool {
        guard let data = prefs.data(forKey:backup) else { return true }
        guard let settings = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:NSNumber] else { return false }
        let current = snapshot()
        var target = current
        for (key,owned) in values where current[key] == owned { target[key] = settings[key] }
        guard target == current || apply(target) else { return false }
        prefs.removeObject(forKey:"dockOwner")
        prefs.removeObject(forKey:backup)
        prefs.synchronize()
        if guardProcess?.isRunning == true { try? channel?.fileHandleForWriting.write(contentsOf:Data([1])) }
        channel = nil
        guardProcess = nil
        return true
    }
    static func watch() {
        if FileHandle.standardInput.readData(ofLength:1).isEmpty {
            prefs.synchronize()
            if prefs.string(forKey:"dockOwner") == CommandLine.arguments.last { _ = restore() }
        }
    }
}
extension Controller {
    @objc func dockMode() {
        let alert = NSAlert()
        if !Dock.active {
            alert.messageText = "Use Drift in place of the Dock?"
            alert.informativeText = "Drift will enable Dock auto-hide and delay its appearance for a day. The Dock restarts briefly. Choose Restore Apple Dock in the wave menu or quit Drift to restore your settings. Drift runs a small recovery helper while this is on."
            alert.addButton(withTitle:"Use Drift")
            alert.addButton(withTitle:"Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        if !(Dock.active ? Dock.restore() : Dock.enable()) {
            let error = NSAlert()
            error.messageText = "Couldn’t update the Dock"
            error.informativeText = Dock.active ? "Choose Restore Apple Dock to retry." : "Dock replacement is off."
            error.runModal()
        }
        hidden = false
        reveal()
        checkPointer()
        menu()
    }
}
