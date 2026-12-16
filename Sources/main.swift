import SwiftUI
import Combine

final class IslandPanel: NSPanel {
    // This panel deliberately occupies the menu-bar area, even after a display change.
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
    var moved: (() -> Void)?
    var scroll: ((NSEvent) -> Void)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .mouseMoved { moved?() }
        if event.type == .scrollWheel {
            if event.momentumPhase.isEmpty && !event.phase.contains(.cancelled) { scroll?(event) }
            return
        }
        super.sendEvent(event)
    }
}

final class Surface: NSHostingView<Island> {
    var check: () -> Void = {}
    private var area: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard area == nil else { return }
        let next = NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.mouseMoved,.activeAlways,.inVisibleRect],
                                  owner:self,userInfo:nil)
        addTrackingArea(next)
        area = next
    }
    override func mouseEntered(with event:NSEvent) { check() }
    override func mouseExited(with event:NSEvent) { check() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let player = Playback()
    let layout = Layout()
    var panel: IslandPanel!
    let audio = AudioOutput()
    var gestures = GestureFilter()
    var gesturesEnabled = true
    var announce = true
    var pickerOpen = false
    var displayKey = "alignment"
    var focus = UserDefaults.standard.bool(forKey:"focus")
    private var focusItem: NSMenuItem!
    private var outputsItem: NSMenuItem!
    private var alignmentItem: NSMenuItem!
    var pointerInside = false
    private var recovering = false
    private var recovery: DispatchWorkItem?
    var fine = UserDefaults.standard.bool(forKey:"fineVolume")
    private var previousTrack = ""
    private var lastTick = -1.0
    private var noticeTimer: DispatchWorkItem?
    var songTimer: DispatchWorkItem?
    private var songsItem: NSMenuItem!
    private var lyricsItem: NSMenuItem!
    var status: NSStatusItem!
    var observation: AnyCancellable?
    var delayed: DispatchWorkItem?
    var resize: DispatchWorkItem?
    var previewItem: NSMenuItem!
    var pinItem: NSMenuItem!
    var hapticItem: NSMenuItem!
    var hideItem: NSMenuItem!
    var hidden = false
    var center = CGFloat.zero
    var ceiling = CGFloat.zero

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = IslandPanel(contentRect: .zero,styleMask: [.borderless,.nonactivatingPanel],
                        backing: .buffered,defer: false)
        panel.scroll = { [weak self] event in
            guard let self else { return }
            let sign = event.isDirectionInvertedFromDevice ? 1.0 : -1.0
            if let action = self.gestures.input(dx:event.scrollingDeltaX*sign,dy:-event.scrollingDeltaY*sign,
                time:event.timestamp,began:event.phase.contains(.began),precise:event.hasPreciseScrollingDeltas,fine:self.fine || event.modifierFlags.contains(.option)) {
                self.handle(action)
            }
        }
        audio.onRoute = { [weak self] in self?.refreshPreferences() }
        audio.onOutput = { [weak self] notice in self?.notify(notice,seconds:2.6) }
        audio.allowReport = { [weak self] in
            guard let self else { return false }
            return self.announce && !self.focus && !self.hidden && !self.player.demo
        }
        refreshPreferences()
        audio.start()
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isFloatingPanel = true
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces,.canJoinAllApplications,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        panel.animationBehavior = .none
        let view = Surface(rootView: Island(player: player,layout: layout))
        view.safeAreaRegions = []
        view.sizingOptions = []
        view.check = { [weak self] in self?.checkPointer() }
        panel.moved = view.check
        layout.outputs = { [weak self] in self?.presentOutputs() }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(spaceChanged),
            name:NSWorkspace.activeSpaceDidChangeNotification,object:nil)
        // The hosting view stays at full size even when the window clips its edges.
        let viewport = NSView()
        viewport.clipsToBounds = true
        viewport.addSubview(view)
        panel.contentView = viewport
        layout.expand = { [weak self] in self?.show() }
        layout.togglePin = { [weak self] in self?.pin() }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "waveform",accessibilityDescription: "Cadence")
        status.button?.toolTip = "Cadence"
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Cadence",action: nil,keyEquivalent: "")
        menu.addItem(.separator())
        pinItem = menu.addItem(withTitle: "Keep Open",action: #selector(pin),keyEquivalent: "p")
        previewItem = menu.addItem(withTitle: "Preview",action: #selector(preview),keyEquivalent: "")
        hapticItem = menu.addItem(withTitle: "Trackpad Haptics",action: #selector(toggleHaptics),keyEquivalent: "")
        songsItem = menu.addItem(withTitle: "Show Track Changes",action:#selector(toggleSongs),keyEquivalent:"")
        lyricsItem = menu.addItem(withTitle: "Allow LRCLIB Lyrics",action:#selector(toggleLyrics),keyEquivalent:"")
        outputsItem = menu.addItem(withTitle:"Audio Output",action:nil,keyEquivalent:"")
        focusItem = menu.addItem(withTitle:"Focus Mode",action:#selector(toggleFocus),keyEquivalent:"")
        alignmentItem = menu.addItem(withTitle:"Notch Alignment",action:nil,keyEquivalent:"")
        hideItem = menu.addItem(withTitle: "Hide Island",action: #selector(hide),keyEquivalent: "h")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Cadence",action: #selector(NSApplication.terminate(_:)),keyEquivalent: "q")
        status.menu = menu
        configure()
        observation = player.$track.map { ($0.identity,$0.active,$0.playing) }
            .removeDuplicates { $0 == $1 }.receive(on:DispatchQueue.main).sink { [weak self] id,active,playing in
                guard let self else { return }
                if active && id != self.previousTrack {
                    let initial = self.previousTrack.isEmpty
                    self.previousTrack = id
                    self.songTimer?.cancel()
                    if !initial && !self.focus && !self.recovering && playing && !self.layout.pinned && !self.hidden && (!self.layout.open || self.layout.peek)
                        && !UserDefaults.standard.bool(forKey:"disableSongs") {
                        let task = DispatchWorkItem { [weak self] in
                            guard let self,!self.focus,!self.recovering,!self.hidden,self.player.track.identity == id,
                                  self.player.track.playing,(!self.layout.open || self.layout.peek) else { return }
                            self.show(peek:true)
                            self.dismissLater(2.4)
                        }
                        self.songTimer = task
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.065,execute:task)
                    }
                }
                guard !self.layout.open else { return }
                if active { self.resize?.cancel(); self.fit(false) } else { self.shrink() }
            }
        player.start()
        if CommandLine.arguments.contains("--smoke-test") { smokeTest(); return }
        if CommandLine.arguments.contains("--preview") { preview() }
        else if !UserDefaults.standard.bool(forKey: "introduced") {
            UserDefaults.standard.set(true,forKey: "introduced")
            show()
            dismissLater(4)
        }
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if panel != nil { configure() }
    }
    func configure() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first else { return }
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
           let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() {
            displayKey = "alignment." + (CFUUIDCreateString(nil,uuid) as String)
        }
        center = screen.frame.midX
        ceiling = screen.frame.maxY
        layout.hardware = screen.safeAreaInsets.top > 0
        layout.top = layout.hardware ? screen.safeAreaInsets.top : 32
        layout.notch = 150
        if let left = screen.auxiliaryTopLeftArea,let right = screen.auxiliaryTopRightArea {
            layout.notch = max(100,right.minX-left.maxX)
            center = (left.maxX + right.minX)/2
        }
        let correction = alignment
        center += CGFloat(correction.horizontal)
        layout.notch += CGFloat(correction.width)
        layout.top = max(26,layout.top + CGFloat(correction.height))
        panel.contentView?.subviews.first?.setFrameSize(NSSize(width: layout.width+30,height: layout.height+24))
        fit(layout.open)
        if !hidden { panel.orderFrontRegardless() }
        DispatchQueue.main.async { [weak self] in self?.checkPointer() }
    }
    func fit(_ large: Bool) {
        let width = large ? layout.width+30 : layout.notch+(player.track.active ? 100 : 18)
        let height = large ? layout.height+24 : layout.top+2
        let rect = NSRect(x: center-width/2,y: ceiling-height,width: width,height: height)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.setFrame(rect,display: false)
            if let host = panel.contentView?.subviews.first {
                host.setFrameOrigin(NSPoint(x: (width-host.frame.width)/2,y: panel.frame.height-host.frame.height))
            }
        }
    }
    static func contains(_ p:NSPoint, in frame:NSRect) -> Bool {
        p.x >= frame.minX && p.x <= frame.maxX && p.y >= frame.minY && p.y <= frame.maxY
    }
    private var underPointer:Bool {
        var frame = panel.frame
        if !layout.open {
            let width = layout.notch + (player.track.active ? 100 : 18)
            frame = NSRect(x:center-width/2,y:ceiling-layout.top-2,width:width,height:layout.top+2)
        }
        return Self.contains(NSEvent.mouseLocation,in:frame)
    }
    @objc func spaceChanged() {
        guard !hidden else { return }
        recovering = true
        songTimer?.cancel()
        delayed?.cancel()
        pointerInside = false
        if !layout.pinned {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) { layout.open = false; layout.peek = false }
        }
        fit(layout.open)
        panel.orderFrontRegardless()
        recovery?.cancel()
        let resume = DispatchWorkItem { [weak self] in
            self?.recovering = false
            self?.checkPointer()
        }
        recovery = resume
        DispatchQueue.main.asyncAfter(deadline:.now()+0.15,execute:resume)
    }
    func checkPointer() {
        guard !hidden,!pickerOpen,!recovering else { return }
        let inside = underPointer
        guard pointerInside != inside else { return }
        pointerInside = inside
        if inside && focus && !layout.open { return }
        hover(inside)
    }
    func hover(_ inside: Bool) {
        delayed?.cancel()
        if inside {
            if layout.peek { layout.peek = false; return }
            guard !layout.open else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self,!self.focus,!self.hidden,!self.recovering else { return }
                guard self.underPointer else { self.pointerInside = false; return }
                self.show()
                Touch.tick()
            }
            delayed = work
            DispatchQueue.main.asyncAfter(deadline: .now()+0.045,execute: work)
        } else { dismissLater(0.16) }
    }
    func show(peek: Bool = false) {
        layout.peek = peek
        delayed?.cancel()
        resize?.cancel()
        hidden = false
        fit(true)
        if !panel.isVisible { panel.orderFrontRegardless() }
        layout.open = true
    }
    func dismissLater(_ delay: Double) {
        delayed?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self,!self.pickerOpen,!self.layout.pinned,!self.underPointer else { return }
            self.pointerInside = false
            self.layout.open = false
            self.layout.peek = false
            self.shrink()
        }
        delayed = work
        DispatchQueue.main.asyncAfter(deadline: .now()+delay,execute: work)
    }
    func shrink() {
        resize?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self,!self.layout.open else { return }
            self.fit(false)
        }
        resize = work
        DispatchQueue.main.asyncAfter(deadline: .now()+0.32,execute: work)
    }
    func menuWillOpen(_ menu: NSMenu) {
        focusItem.state = focus ? .on : .off
        outputsItem.submenu = outputMenu()
        alignmentItem.submenu = calibrationMenu()
        songsItem.state = UserDefaults.standard.bool(forKey:"disableSongs") ? .off : .on
        lyricsItem.state = UserDefaults.standard.bool(forKey:"lyricsAllowed") ? .on : .off
        lyricsItem.title = lyricsItem.state == .on ? "Allow LRCLIB Lyrics" : "Lyrics via LRCLIB…"
        hapticItem.state = Touch.enabled ? .on : .off
        previewItem.title = player.demo ? "Exit Preview" : "Silent Preview"
        pinItem.state = layout.pinned ? .on : .off
        hideItem.title = hidden ? "Show Island" : "Hide Island"
    }
    func handle(_ action: GestureAction) {
        switch action {
        case .skip(let id):
            guard player.track.active else { return }
            Touch.tick(.generic)
            player.send(id)
        case .volume(let steps):
            guard gesturesEnabled || player.demo else { return }
            let preview = player.demo
            audio.change(steps,demo:preview) { [weak self] level in
                guard let self, self.player.demo == preview else { return }
                if !self.focus || self.layout.open { self.notify(.volume(level),seconds:0.85) }
            }
            let time = ProcessInfo.processInfo.systemUptime
            if time-lastTick > 0.055 { Touch.tick(); lastTick = time }
        }
    }
    func notify(_ notice: Notice,seconds: Double) {
        guard !hidden else { return }
        noticeTimer?.cancel()
        if layout.notice != notice { layout.notice = notice }
        if !layout.open || layout.peek { show() }
        let task = DispatchWorkItem { [weak self] in self?.layout.notice = nil }
        noticeTimer = task
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:task)
        dismissLater(seconds)
    }
    @objc func outputInfo() {
        if player.demo { notify(.output("airpodspro","AirPods · Preview","L 90%   R 95%   Case 60%"),seconds:3.5) }
        else { audio.report(manual:true) }
    }
    @objc func toggleSongs() {
        let d = UserDefaults.standard
        d.set(!d.bool(forKey:"disableSongs"),forKey:"disableSongs")
        songTimer?.cancel()
    }
    @objc func toggleLyrics() {
        let d = UserDefaults.standard
        if d.bool(forKey:"lyricsAllowed") {
            d.set(false,forKey:"lyricsAllowed")
            layout.lines = false
        } else {
            show()
            layout.lines = true
            dismissLater(8)
        }
    }
    @objc func toggleHaptics() {
        Touch.enabled.toggle()
        Touch.tick()
    }
    @objc func preview() {
        player.preview(!player.demo)
        show()
        dismissLater(player.demo ? 7 : 1)
    }
    @objc func pin() {
        Touch.tick()
        layout.pinned.toggle()
        if layout.pinned { show() } else { dismissLater(0.3) }
    }
    @objc func hide() {
        if hidden { show(); dismissLater(2) }
        else {
            delayed?.cancel()
            pointerInside = false
            hidden = true
            layout.peek = false
            layout.pinned = false
            layout.open = false
            panel.orderOut(nil)
        }
    }
    func applicationWillTerminate(_ notification: Notification) { audio.stop(); player.stop() }
}
let app = NSApplication.shared
let controller = Controller()
app.setActivationPolicy(.accessory)
app.delegate = controller
app.run()
