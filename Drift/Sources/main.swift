import SwiftUI
import Carbon

class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
    init() {
        super.init(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        hasShadow = false
        isReleasedWhenClosed = false
    }
}

@MainActor class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let m = Model()
    var shields = Set<String>()
    var restartPipe:Pipe?
    var spaceKey:EventHotKeyRef?
    var sourceWidget:Widget?
    var standalone = false
    var searchDisplay = CGRect.zero
    var notch:NotchController?
    var settings:NSWindow?
    let preview = Panel()
    let previewStore = PreviewStore()
    var sampler:Timer?
    var showingHardware = false
    var hoverWork:DispatchWorkItem?
    var previewDismiss:DispatchWorkItem?
    var retract:DispatchWorkItem?
    var hoveringTile = false
    var folded = false
    var hideFinish:DispatchWorkItem?
    var holdUntil:TimeInterval = 0
    var edgeCheck:Timer?
    #if DEBUG
    var simulatedPointer:NSPoint?
    #endif
    var generation = 0
    var displayBounds = CGRect.zero
    var secondaryEdges:[CGRect] = []
    var workBounds = CGRect.zero
    var scanning = false
    var lastScan = Date.distantPast
    let bar = Panel(), panel = Panel()
    let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    var top = prefs.bool(forKey:"top")
    var hidden = false
    var keys = [EventHotKeyRef]()
    var failed = [String]()
    func applicationDidFinishLaunching(_ notification: Notification) {
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(reopenDrift),name:.init("local.drift.show"),object:nil)
        if Dock.active { _ = Dock.restore() }
        SpotlightKey.recover()
        // A running instance can hand off an existing replacement session during an update.
        let resume = prefs.double(forKey:"resumeDockUntil")
        prefs.removeObject(forKey:"resumeDockUntil")
        if !Session.safe && resume > Date().timeIntervalSince1970 && !Dock.active { _ = Dock.enable() }
        if !Session.testing { m.loadTimer() }
        m.changed = { [weak self] in self?.layout() }
        if !Session.safe {
            syncNotch()
            if !Session.testing { m.player.start() }
        }
        if m.shelf.enabled && !Session.safe && !Session.testing { m.shelf.configure(true) }
        m.hint = { [weak self] kind,x in self?.hint(kind,x:x) }
        m.hover = { [weak self] entry,x in self?.hover(entry,x:x) }
        bar.acceptsMouseMovedEvents = true
        bar.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.dockWindow))+1)
        panel.level = NSWindow.Level(rawValue:bar.level.rawValue+1)
        preview.level = panel.level
        observeEdge()
        observeSessions()
        m.launchFrom = { [weak self] p,w in self?.display(p,source:w) }
        m.show = { [weak self] p in self?.display(p,source:self?.sourceWidget) }
        m.close = { [weak self] in
            guard let self else { return }
            self.m.cancelWindows()
            self.panel.orderOut(nil)
            self.standalone = false
            self.m.previewKey = false
            self.m.actionsOpen = false
            self.m.allowSpacePreview = false
            self.endPreview()
            self.checkPointer()
            DispatchQueue.main.async {
                if !self.panel.isVisible {
                    self.panel.contentView = nil
                    self.m.windows = []
                }
            }
        }
        panel.delegate = self
        let host = NSHostingView(rootView:Bar(m:m))
        host.sizingOptions = []
        bar.contentView = host
        if !m.skin.order.contains(where:m.visible) { m.setVisible(.launch,true) }
        status.button?.image = NSImage(systemSymbolName:"water.waves",accessibilityDescription:"Drift")
        register()
        configureSpace()
        menu()
        for event in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification,NSWorkspace.didActivateApplicationNotification,NSWorkspace.activeSpaceDidChangeNotification] {
            workspace.notificationCenter.addObserver(self,selector:#selector(refresh),name:event,object:nil)
        }
        NotificationCenter.default.addObserver(self,selector:#selector(refresh),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        for name in [NSWorkspace.didMountNotification,NSWorkspace.didUnmountNotification] {
            workspace.notificationCenter.addObserver(self,selector:#selector(volumesChanged),name:name,object:nil)
        }
        refresh()
        showFor(seconds:4)
        _ = m.meter.read()
        m.sample()
        setupSampling()
        scan()

        NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [self] e in
            if (panel.firstResponder as? NSTextView)?.hasMarkedText() == true && panel.isKeyWindow { return e }
            if panel.isKeyWindow && (m.page == .search || m.page == .windows) {
                let command = e.modifierFlags.contains(.command)
                let modal = m.previewKey || m.actionsOpen
                let space = e.keyCode == 49 && !command && !e.modifierFlags.contains(.shift)
                let composing = (panel.firstResponder as? NSTextView)?.hasMarkedText() == true
                if !composing && ((command && [40,16,36].contains(e.keyCode)) ||
                    (modal && [53,36,76,125,126].contains(e.keyCode)) ||
                    (space && (m.previewKey || m.allowSpacePreview))) {
                    NotificationCenter.default.post(name:.resultKey,object:e)
                    return nil
                }
            }
            if e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
               let key = e.charactersIgnoringModifiers?.lowercased() {
                if key == "," { openSettings(); return nil }
                if key == "w", settings?.isKeyWindow == true { settings?.close(); return nil }
                if let field = NSApp.keyWindow?.firstResponder as? NSTextView {
                    switch key {
                    case "v": field.paste(nil)
                    case "c": field.copy(nil)
                    case "x": field.cut(nil)
                    case "a": field.selectAll(nil)
                    case "z": field.undoManager?.undo()
                    default: return e
                    }
                    return nil
                }
            }
            if panel.isVisible && e.keyCode == 53 { m.close(); return nil }
            if (panel.firstResponder as? NSTextView)?.hasMarkedText() == true && panel.isKeyWindow { return e }
            if panel.isKeyWindow && (m.page == .search || m.page == .windows) && [125,126].contains(e.keyCode) {
                NotificationCenter.default.post(name:.driftArrow,object:e)
                return nil
            }
            return e
        }
        NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [self] _ in if panel.isVisible && !Session.testing { m.close() } }
    }
    func scan() {
        guard !scanning, Date().timeIntervalSince(lastScan) > 30 else { return }
        scanning = true
        m.resolvePins()
        lastScan = Date()
        DispatchQueue.global(qos:.utility).async {
            let list = discover()
            DispatchQueue.main.async { self.scanning = false; self.m.catalog = list }
        }
    }
    @objc func volumesChanged() { m.resolvePins() }
    @objc func refresh() {
        if preview.isVisible || hoverWork != nil { endPreview() }
        m.refresh()
        layout()
    }
    @objc func layout() {
        let screens = NSScreen.screens
        guard let screen = screens.first(where:{ $0.frame == displayBounds }) ?? screens.first else { return }
        let f = screen.visibleFrame
        workBounds = f
        displayBounds = screen.frame
        setupSampling()
        let widgets = m.skin.order.filter(m.visible)
        var reserve = 20 + Double(max(0,widgets.count-1))*m.skin.gap
        for w in widgets {
            switch w {
            case .launch: reserve += 48
            case .apps: reserve += 52
            case .home: reserve += m.compactHome ? 116 : 196
            case .clips: reserve += 44
            case .stats: reserve += (prefs.bool(forKey:"noRAM") || prefs.bool(forKey:"noCPU")) ? 87 : 160
            case .date: reserve += 100
            }
        }
        let stride = 40 + m.skin.iconGap
        let available = (f.width/m.skin.size-reserve)/stride
        let limit = min(Int(prefs.object(forKey:"appLimit") as? Double ?? 15),max(1,Int(available)))
        if m.limit != limit { m.limit = limit }
        let base = reserve + (widgets.contains(.apps) ? Double(min(limit,m.apps.count))*stride : 0)
        let scale = min(m.skin.size,f.width/base)
        if m.scale != scale { m.scale = scale }
        let width = ceil(base*scale)
        let height = ceil(80*scale)
        let y = top ? f.maxY-height-1 : f.minY+1
        let dockRect = NSRect(x:round(f.midX-width/2),y:y,width:width,height:height)
        if bar.frame != dockRect { bar.setFrame(dockRect,display:true) }
        secondaryEdges = screens.filter { $0 !== screen }.map(\.frame)
        if panel.isVisible { DispatchQueue.main.async { [weak self] in self?.positionPanel() } }
    }
    func windowDidResignKey(_ notification: Notification) {
        guard !Session.testing,(notification.object as? NSWindow) === panel else { return }
        DispatchQueue.main.async { if !self.panel.isKeyWindow { self.m.close() } }
    }
    func display(_ page: Page,source:Widget? = nil) {
        if settings != nil && m.editing { settings?.close() }
        if notch?.layout.pinned == false { notch?.leaveForAction() }
        let wantsSearch = source == nil && page == .search
        if panel.isVisible && page == m.page && wantsSearch == standalone { pulse(.generic); m.close(); return }
        if panel.isVisible && wantsSearch != standalone { m.close() }
        m.actionsOpen = false
        m.previewKey = false
        m.allowSpacePreview = false
        standalone = wantsSearch
        if standalone {
            searchDisplay = NSScreen.screens.first(where:{ $0.frame.contains(NSEvent.mouseLocation) })?.frame ?? .zero
        }
        sourceWidget = source
        endPreview()
        pulse(.generic)
        if standalone {
            if automatic && !folded { fold() }
        } else { reveal() }
        withAnimation(snap) { m.page = page }
        if page == .windows { m.switchList() }
        if page == .search { scan() }
        if !panel.isVisible {
            if standalone {
                let host = NSHostingView(rootView:KeyboardSearch(m:m))
                host.sizingOptions = []
                panel.contentView = host
            } else {
                let host = NSHostingView(rootView:FitSurface(size:CGSize(width:514,height:464)) { [m] in Dashboard(m:m) })
                host.sizingOptions = []
                panel.contentView = host
            }
            positionPanel()
            let origin = panel.frame.origin
            if motion && !standalone { panel.setFrameOrigin(NSPoint(x:origin.x,y:origin.y+(top ? 22 : -22))) }
            panel.alphaValue = 0
            panel.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = motion ? (standalone ? 0.11 : 0.17) : 0.01
                context.timingFunction = CAMediaTimingFunction(controlPoints:0.18,0.95,0.28,1.12)
                panel.animator().setFrameOrigin(origin)
                panel.animator().alphaValue = 1
            }
        } else { positionPanel() }
    }
    func menu() {
        let menu = NSMenu()
        func item(_ title:String,_ action:Selector,_ checked:Bool = false) {
            let i = menu.addItem(withTitle:title,action:action,keyEquivalent:"")
            i.target = self
            i.state = checked ? .on : .off
        }
        item("Search    "+searchShortcut,#selector(search))
        item("Presentation Mode",#selector(presentation),shields.contains("presentation"))
        item("Settings…",#selector(openSettings))
        item(hidden || folded ? "Show Bar for 5 Seconds" : "Hide Bar",#selector(toggle))
        let tools = NSMenu()
        for (title,action) in [("Home    ⌃⌥H",#selector(home)),("Switch    ⌃⌥W",#selector(switcher)),("Clipboard    ⌃⌥V",#selector(clips)),("Mission Control",#selector(mission))] {
            tools.addItem(withTitle:title,action:action,keyEquivalent:"").target = self
        }
        menu.addItem(withTitle:"Tools",action:nil,keyEquivalent:"").submenu = tools
        if let notch {
            notch.menu.supermenu?.items.first(where: { $0.submenu === notch.menu })?.submenu = nil
            menu.addItem(withTitle:"Dynamic Island",action:nil,keyEquivalent:"").submenu = notch.menu
        }
        menu.addItem(.separator())
        item(Dock.active ? "Restore Apple Dock" : "Replace Apple Dock…",#selector(dockMode))
        item("Restore macOS controls…",#selector(restoreControls))
        item("Quit Drift",#selector(quit))
        for name in failed { menu.addItem(withTitle:name+" shortcut unavailable",action:nil,keyEquivalent:"") }
        status.menu = menu
    }
    @objc func search() { display(.search) }
    @objc func switcher() { display(.windows) }
    @objc func home() { display(.home) }
    @objc func move() { top.toggle(); prefs.set(top,forKey:"top"); layout(); reveal(); checkPointer(); menu() }
    @objc func toggle() {
        if hidden || folded {
            showFor(seconds:5)
        } else {
            hidden = true
            cancelHide()
            endPreview()
            m.player.visible = false
            bar.orderOut(nil)
            setupSampling()
        }
        menu()
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        showFor(seconds:5)
        menu()
        return true
    }
    @objc func quit() { NSApp.terminate(nil) }
    private var registeredHandler = false
    func register() {
        if Session.testing { return }
        if !registeredHandler {
        registeredHandler = true
        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _,evt,_ in
            var id = EventHotKeyID()
            GetEventParameter(evt,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)
            if let c = NSApp.delegate as? Controller {
                c.display(id.id == 1 ? .search : id.id == 2 ? .windows : id.id == 3 ? .home : .clips)
            }
            return noErr
        },1,&spec,nil,nil)
        }
        for (i,code) in [kVK_Space,kVK_ANSI_W,kVK_ANSI_H,kVK_ANSI_V].enumerated() {
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(code), UInt32(controlKey | (i == 0 && prefs.bool(forKey:"alternateKey") ? shiftKey : optionKey)), EventHotKeyID(signature:0x44524654,id:UInt32(i+1)), GetApplicationEventTarget(),0,&ref) == noErr, let r = ref {
                keys.append(r)
            } else { failed.append(["Launch","Switch","Home","Clips"][i]) }
        }
    }
}

MainActor.assumeIsolated {
if CommandLine.arguments.contains("--space-guard") { SpotlightKey.watch(); exit(0) }
if CommandLine.arguments.contains("--dock-guard") { Dock.watch(); exit(0) }
if CommandLine.arguments.contains("--after-quit") {
    _ = FileHandle.standardInput.readData(ofLength:1)
}
guard Session.claim() else { exit(0) }
Session.migrate()
let app = NSApplication.shared
let controller = Controller()
app.setActivationPolicy(.accessory)
app.delegate = controller
#if DEBUG
if CommandLine.arguments.contains("--smoke") { controller.smokeTest() }
#endif
app.run()
}
