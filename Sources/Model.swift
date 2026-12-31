import Cocoa
import SwiftUI

var workspace:NSWorkspace { NSWorkspace.shared }
#if DEBUG
var prefs:UserDefaults { UserDefaults(suiteName:"local.drift.test.prefs")! }
#else
var prefs:UserDefaults { UserDefaults.standard }
#endif
enum Page: String, CaseIterable { case home = "Home", search = "Search", windows = "Switch", clips = "Clips" }
struct Entry: Identifiable, Sendable {
    let url: URL
    var id: String { url.path }
    let name:String
    let normalized:String
    init(url:URL) {
        self.url = url
        name = url.deletingPathExtension().lastPathComponent
        normalized = name.lowercased()
    }
    var running: NSRunningApplication? { workspace.runningApplications.first { $0.bundleURL?.path == id } }
    func open() {
        running?.unhide()
        workspace.openApplication(at:url,configuration:.init())
    }
}
// Keep the non-Sendable AX handle inside the worker that owns it.
actor WindowLookup {
    private var windows:[String:(pid_t,AXUIElement)] = [:]
    func scan(_ targets:[(Choice,pid_t?)]) -> [Choice] {
        var result = [Choice]()
        let end = ProcessInfo.processInfo.systemUptime + 1.5
        for (row,pid) in targets {
            guard !Task.isCancelled else { return [] }
            guard let pid,ProcessInfo.processInfo.systemUptime < end else { result.append(row); continue }
            let ax = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(ax,0.08)
            guard let list = attribute(ax,kAXWindowsAttribute) as? [AXUIElement], !list.isEmpty else { result.append(row); continue }
            for (i,w) in list.prefix(64).enumerated() {
                guard !Task.isCancelled else { return [] }
                AXUIElementSetMessagingTimeout(w,0.06)
                let title = ProcessInfo.processInfo.systemUptime < end ? attribute(w,kAXTitleAttribute) as? String ?? "" : ""
                let key = i == 0 ? row.id : row.id+"#"+String(i)
                windows[key] = (pid,w)
                result.append(Choice(id:key,app:row.app,detail:title.isEmpty ? "Window "+String(i+1) : title,window:self))
            }
        }
        return result
    }
    func raise(_ key:String,pid:pid_t) {
        guard let (owner,element) = windows[key], owner == pid else { return }
        AXUIElementSetAttributeValue(element,kAXMinimizedAttribute as CFString,kCFBooleanFalse)
        AXUIElementPerformAction(element,kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(element,kAXMainAttribute as CFString,kCFBooleanTrue)
    }
}
struct Choice: Identifiable, Sendable {
    let id:String
    let app:Entry
    let detail:String
    var window:WindowLookup?
    @MainActor func select() {
        guard let window, let running = app.running else { app.open(); return }
        running.unhide()
        running.activate()
        let pid = running.processIdentifier
        Task { await window.raise(id,pid:pid) }
    }
}
func attribute(_ obj: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(obj, key as CFString, &result)
    return result
}
func discover() -> [Entry] {
    var paths = Set<String>()
    for root in ["/Applications","/System/Applications","/System/Library/CoreServices/Applications", NSHomeDirectory()+"/Applications"] {
        guard let files = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles,.skipsPackageDescendants]) else { continue }
        for case let url as URL in files where url.pathExtension == "app" {
            if url.path != Bundle.main.bundleURL.path { paths.insert(url.path) }
        }
    }
    return paths.map { Entry(url: URL(fileURLWithPath: $0)) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}
struct TaskItem: Codable, Identifiable {
    var id = UUID()
    var title: String
    var done = false
}
struct LoadMeter {
    var previous: (UInt64,UInt64)?
    mutating func read() -> Int {
        var cpu = host_cpu_load_info()
        var size = mach_msg_type_number_t(MemoryLayout.size(ofValue:cpu)/4)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_,host) }
        let status = withUnsafeMutablePointer(to:&cpu) { ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:Int(size)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &size)
            }
        }
        guard status == KERN_SUCCESS else { return 0 }
        let t = cpu.cpu_ticks
        let busy = UInt64(t.0)+UInt64(t.1)+UInt64(t.3), idle = UInt64(t.2)
        defer { previous = (busy,idle) }
        guard let p = previous, busy >= p.0, idle >= p.1 else { return 0 }
        let delta = busy - p.0
        return Int(100*delta/max(1,delta+(idle-p.1)))
    }
}
@MainActor class Model: ObservableObject {
    var actionsOpen = false
    var previewKey = false
    var allowSpacePreview = false
    var compactHome:Bool { shielded ||  (NSApp.delegate as? Controller)?.notch?.hidden == false && !prefs.bool(forKey:"duplicatePlayer") }
    var frames = [String:CGRect]()
    @Published var shielded = false
    @Published var spaceActive = false
    var launchFrom:(Page,Widget)->Void = {_,_ in}
    let player = Playback()
    @Published var editing = false
    @Published var scale = 1.0
    @Published var skin = Skin.read() {
        didSet {
            prefs.set(try? JSONEncoder().encode(skin),forKey:"barStyle")
            changed()
        }
    }
    var changed:()->Void = {}
    let shelf = Shelf()
    var hover:(Entry?,CGFloat)->Void = {_,_ in}
    var hint:(Hint?,CGFloat)->Void = {_,_ in}
    @Published var hardware = Hardware()
    @Published var tucked = false
    @Published var page = Page.home
    @Published var running = [Entry]()
    @Published var catalog = [Entry]()
    @Published var windows = [Choice]()
    @Published var active = ""
    @Published var cpu = 0
    @Published var limit = 10
    @Published var trusted = false
    @Published var pins = prefs.stringArray(forKey:"pins") ?? ["/System/Library/CoreServices/Finder.app","/Applications/Safari.app","/System/Applications/Notes.app"] {
        didSet { prefs.set(pins,forKey:"pins"); resolvePins(); changed() }
    }
    @Published var tasks = (try? JSONDecoder().decode([TaskItem].self,from:prefs.data(forKey:"tasks") ?? Data())) ?? [] {
        didSet { saveTasks() }
    }
    func saveTasks() {
        if prefs.bool(forKey:"volatileTasks") { prefs.removeObject(forKey:"tasks") }
        else { prefs.set(try? JSONEncoder().encode(tasks),forKey:"tasks") }
    }
    @Published var remaining = 0
    var deadline: Date?
    var countdown: Timer?
    var meter = LoadMeter()
    var show: (Page)->Void = {_ in}
    var close: ()->Void = {}
    var clock: String { String(format:"%02d:%02d",remaining/60,remaining%60) }
    @Published var paused = false
    @Published var completed = false
    var duration = 0
    func start(_ minutes:Int) {
        guard (0...720).contains(minutes) else { return }
        if remaining > 0 && minutes > 0 {
            let prompt = NSAlert()
            prompt.messageText = "Replace the current timer?"
            prompt.informativeText = clock+" left. Start a new "+String(minutes)+" minute session?"
            prompt.addButton(withTitle:"Replace")
            prompt.addButton(withTitle:"Cancel")
            guard prompt.runModal() == .alertFirstButtonReturn else { return }
        }
        pulse()
        duration = minutes*60
        remaining = duration
        completed = false
        resumeTimer()
    }
    func resumeTimer() {
        countdown?.invalidate()
        paused = false
        deadline = nil
        if remaining > 0 {
            deadline = Date().addingTimeInterval(Double(remaining))
            countdown = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            countdown?.tolerance = 0.08
        }
        saveTimer()
    }
    func pauseTimer() {
        guard remaining > 0 else { return }
        if paused { resumeTimer(); return }
        tick()
        guard remaining > 0 else { return }
        countdown?.invalidate()
        paused = true
        deadline = nil
        saveTimer()
    }
    func extendTimer() {
        guard remaining > 0, duration <= 715*60 else { return }
        duration += 300
        remaining += 300
        if !paused { resumeTimer() } else { saveTimer() }
    }
    func saveTimer() {
        guard prefs.bool(forKey:"restoreTimer"),remaining > 0 else { prefs.removeObject(forKey:"timerState"); return }
        prefs.set([Double(duration),Double(remaining),deadline?.timeIntervalSince1970 ?? 0],forKey:"timerState")
    }
    func loadTimer() {
        guard prefs.bool(forKey:"restoreTimer"), let values = prefs.array(forKey:"timerState") as? [Double],values.count == 3,
              (1...43200).contains(values[0]),(1...values[0]).contains(values[1]),values[2].isFinite else { return }
        duration = Int(values[0])
        paused = values[2] == 0
        remaining = paused ? Int(values[1]) : Int(max(0,min(values[0],ceil(values[2]-Date().timeIntervalSince1970))))
        completed = remaining == 0
        if !paused { resumeTimer() }
    }
    func tick() {
        guard let end = deadline else { return }
        remaining = max(0,Int(ceil(end.timeIntervalSinceNow)))
        if remaining == 0 {
            countdown?.invalidate()
            deadline = nil
            completed = true
            saveTimer()
            NSSound(named:"Glass")?.play()
        }
    }
    @Published var missingPins = Set<String>()
    private var pendingPins:DispatchWorkItem?
    func resolvePins() {
        pendingPins?.cancel()
        let paths = pins
        let task = DispatchWorkItem { [weak self] in
            let missing = Set(paths.filter { !FileManager.default.fileExists(atPath:$0) })
            DispatchQueue.main.async {
                guard let self, self.pins == paths, self.missingPins != missing else { return }
                self.missingPins = missing
                self.changed()
            }
        }
        pendingPins = task
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+0.15,execute:task)
    }
    var apps: [Entry] {
        pins.filter { !missingPins.contains($0) }.map { Entry(url:URL(fileURLWithPath:$0)) } + (prefs.bool(forKey:"onlyPins") ? [] : running.filter { !pins.contains($0.id) })
    }
    func pin(_ entry: Entry) {
        pulse(.levelChange)
        if pins.contains(entry.id) { pins.removeAll { $0 == entry.id } }
        else { pins.append(entry.id) }
    }
    func refresh() {
        var seen = Set<String>()
        running = workspace.runningApplications.compactMap {
            guard $0.activationPolicy == .regular, let url = $0.bundleURL, seen.insert(url.path).inserted else { return nil }
            return Entry(url:url)
        }
        if let app = workspace.frontmostApplication, app != NSRunningApplication.current { active = app.bundleURL?.path ?? "" }
    }
    private var lookup:Task<Void,Never>?
    func cancelWindows() { lookup?.cancel(); lookup = nil }
    func switchList() {
        cancelWindows()
        trusted = !shielded && !Session.testing && !Session.safe && AXIsProcessTrusted()
        let initial = running.map { Choice(id:$0.id,app:$0,detail:"Running app") }
        windows = initial
        guard trusted else { return }
        let targets = initial.map { ($0,$0.app.running?.processIdentifier) }
        lookup = Task.detached(priority:.userInitiated) { [weak self] in
            let result = await WindowLookup().scan(targets)
            await self?.applyWindows(result)
        }
    }
    @MainActor private func applyWindows(_ result:[Choice]) {
        if !Task.isCancelled && !shielded { windows = result }
    }
}
