import Cocoa

// Query the live shortcut first. Never change a remapped or already-disabled key.
@MainActor enum SpotlightKey {
    private static let handle = UnsafeMutableRawPointer(bitPattern:-2)
    private static let enabled = dlsym(handle,"CGSIsSymbolicHotKeyEnabled").map { unsafeBitCast($0,to:(@convention(c)(Int32)->Bool).self) }
    private static let setEnabled = dlsym(handle,"CGSSetSymbolicHotKeyEnabled").map { unsafeBitCast($0,to:(@convention(c)(Int32,Bool)->Void).self) }
    private static let binding = dlsym(handle,"CGSGetSymbolicHotKeyValue").map {
        unsafeBitCast($0,to:(@convention(c)(Int32,UnsafeMutablePointer<UInt16>,UnsafeMutablePointer<UInt16>,UnsafeMutablePointer<UInt64>)->Int32).self)
    }
    private static var watcher:Process?
    private static var pipe:Pipe?
    static var pending:Bool { prefs.string(forKey:"spaceOwner") != nil }
    static var isDefault:Bool {
        var char:UInt16 = 0,key:UInt16 = 0,flags:UInt64 = 0
        return binding?(64,&char,&key,&flags) == 0 && key == 49 && flags == 1048576
    }
    static func suspend() -> Bool {
        guard let on = enabled?(64), !pending else { return false }
        var ch:UInt16 = 0, key:UInt16 = 0, flags:UInt64 = 0
        guard binding?(64,&ch,&key,&flags) == 0 else { return false }
        guard on && isDefault else { return true }
        guard setEnabled != nil else { return false }
        let p = Process(), input = Pipe()
        p.executableURL = Bundle.main.executableURL
        let owner = UUID().uuidString
        p.arguments = ["--space-guard",owner]
        p.standardInput = input
        do { try p.run() } catch { return false }
        prefs.set(owner,forKey:"spaceOwner")
        guard prefs.synchronize() else { prefs.removeObject(forKey:"spaceOwner"); try? input.fileHandleForWriting.close(); return false }
        p.terminationHandler = { _ in
            DispatchQueue.main.async {
                guard prefs.string(forKey:"spaceOwner") == owner, let c = NSApp.delegate as? Controller else { return }
                prefs.set(true,forKey:"useAppleSearch")
                c.configureSpace()
                c.menu()
            }
        }
        watcher = p
        pipe = input
        setEnabled?(64,false)
        if enabled?(64) == false { return true }
        restore()
        return false
    }
    static func restore() {
        recover()
        try? pipe?.fileHandleForWriting.close()
        pipe = nil
        watcher = nil
    }
    static func watch() {
        _ = FileHandle.standardInput.readData(ofLength:1)
        prefs.synchronize()
        if prefs.string(forKey:"spaceOwner") == CommandLine.arguments.last { recover() }
    }
    static func recover() {
        guard !Session.testing, pending, let on = enabled?(64) else { return }
        if !on {
            guard isDefault else { return }
            setEnabled?(64,true)
            guard enabled?(64) == true else { return }
        }
        prefs.removeObject(forKey:"spaceOwner")
        prefs.synchronize()
    }
}
