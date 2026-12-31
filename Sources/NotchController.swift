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

final class Surface: NSHostingView<NotchView> {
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

@MainActor final class NotchController: NSObject, NSMenuDelegate {
    let player: Playback
    init(player:Playback) { self.player = player; super.init() }
    let menu = NSMenu()
    let layout = Layout()
    var panel: IslandPanel!
    let audio = AudioOutput()
    var gestures = GestureFilter()
    var gesturesEnabled = true
    var announce = true
    var pickerOpen = false
    var displayKey = "alignment"
    var focus = prefs.bool(forKey:"focus")
    private var focusItem: NSMenuItem!
    private var outputsItem: NSMenuItem!
    private var alignmentItem: NSMenuItem!
    var pointerInside = false
    private var recovering = false
    private var recovery: DispatchWorkItem?
    var fine = prefs.bool(forKey:"fineVolume")
    private var previousTrack = ""
    private var lastTick = -1.0
    private var noticeTimer: DispatchWorkItem?
    var songTimer: DispatchWorkItem?
    private var songsItem: NSMenuItem!
    private var lyricsItem: NSMenuItem!

    var observation: AnyCancellable?
    private var lastDismissal = -10.0
    var observers = Set<AnyCancellable>()
    func refreshStyle() {
        layout.quiet = prefs.bool(forKey:"calm")
        layout.cardSize = prefs.double(forKey:"islandScale")
        configure()
    }
    func leaveForAction() {
        guard !layout.pinned else { return }
        delayed?.cancel()
        songTimer?.cancel()
        lastDismissal = ProcessInfo.processInfo.systemUptime
        pointerInside = false
        if player.demo { player.preview(false) }
        layout.open = false
        layout.peek = false
        shrink()
    }
    var delayed: DispatchWorkItem?
    var resize: DispatchWorkItem?
    var previewTimeout:DispatchWorkItem?
    var previewItem: NSMenuItem!
    var pinItem: NSMenuItem!

    var hideItem: NSMenuItem!
    var hidden = false
    var center = CGFloat.zero
    var ceiling = CGFloat.zero

    func start() {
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
        if !Session.testing { refreshPreferences(); audio.start() }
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
        let view = Surface(rootView: NotchView(player: player,layout: layout))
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
        layout.expand = { [weak self] in
            pulse()
            self?.show()
            self?.dismissLater(2.5)
        }
        if let c = NSApp.delegate as? Controller {
            layout.openPage = { [weak self,weak c] page in
                self?.leaveForAction()
                c?.display(page)
            }
            layout.settings = { [weak self,weak c] in
                pulse()
                self?.leaveForAction()
                c?.openSettings()
            }
            layout.timer = { [weak self,weak c] in
                guard let c else { return }
                if c.m.remaining > 0 || c.m.completed { self?.layout.timerOpen = true }
                else { c.m.start(25) }
            }
            layout.pauseTimer = { [weak c] in c?.m.pauseTimer() }
            layout.extendTimer = { [weak c] in c?.m.extendTimer() }
            layout.endTimer = { [weak self, weak c] in self?.layout.timerOpen = false; c?.m.start(0) }
            c.m.$paused.removeDuplicates().sink { [weak self] in self?.layout.paused = $0 }.store(in:&observers)
            c.m.$completed.removeDuplicates().sink { [weak self] done in
                self?.layout.finished = done
                if !done { self?.layout.timerOpen = false }
            }.store(in:&observers)
            c.m.$skin.removeDuplicates().sink { [weak self] value in
                guard let self else { return }
                let before = self.layout.scale
                self.layout.skin = value
                if before != self.layout.scale { self.configure() }
            }.store(in:&observers)
            c.m.$remaining.removeDuplicates().sink { [weak self, weak c] value in
                self?.layout.duration = c?.m.duration ?? 0
                self?.layout.remaining = value }.store(in:&observers)
        }
        layout.togglePin = { [weak self] in self?.pin() }
        menu.delegate = self

        pinItem = menu.addItem(withTitle: "Keep Open",action: #selector(pin),keyEquivalent: "p")
        previewItem = menu.addItem(withTitle: "Preview",action: #selector(preview),keyEquivalent: "")

        songsItem = menu.addItem(withTitle: "Show Track Changes",action:#selector(toggleSongs),keyEquivalent:"")
        lyricsItem = menu.addItem(withTitle: "Allow LRCLIB Lyrics",action:#selector(toggleLyrics),keyEquivalent:"")
        outputsItem = menu.addItem(withTitle:"Audio Output",action:nil,keyEquivalent:"")
        focusItem = menu.addItem(withTitle:"Click to Expand",action:#selector(toggleFocus),keyEquivalent:"")
        alignmentItem = menu.addItem(withTitle:"Notch Alignment",action:nil,keyEquivalent:"")
        hideItem = menu.addItem(withTitle: "Hide Island",action: #selector(hide),keyEquivalent: "h")
        for item in menu.items { item.target = self }
        NotificationCenter.default.addObserver(self,selector:#selector(screenChanged),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        configure()
        observation = player.$track.map { ($0.identity,$0.active,$0.playing) }
            .removeDuplicates { $0 == $1 }.receive(on:DispatchQueue.main).sink { [weak self] id,active,playing in
                guard let self else { return }
                if active && id != self.previousTrack {
                    let initial = self.previousTrack.isEmpty
                    self.previousTrack = id
                    self.songTimer?.cancel()
                    if !initial && !self.focus && !self.recovering && playing && !self.layout.pinned && !self.hidden && (!self.layout.open || self.layout.peek)
                        && !prefs.bool(forKey:"disableSongs") {
                        let task = DispatchWorkItem { [weak self] in
                            guard let self,!self.focus,!self.recovering,!self.hidden,self.player.track.identity == id,
                                  self.player.track.playing,ProcessInfo.processInfo.systemUptime-self.lastDismissal > 0.5,(!self.layout.open || self.layout.peek) else { return }
                            if let c = NSApp.delegate as? Controller, c.panel.isVisible || c.m.editing { return }
                            guard NSEvent.pressedMouseButtons == 0 else { return }
                            self.show(peek:true)
                            self.dismissLater(2.4)
                        }
                        self.songTimer = task
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.065,execute:task)
                    }
                }
            }
    }
    @objc func screenChanged() { configure() }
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
        let width = large ? layout.width+30 : layout.capWidth
        let height = large ? layout.height+24 : layout.top+2
        let rect = NSRect(x: center-width/2,y: ceiling-height,width: width,height: height)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            if panel.frame != rect { panel.setFrame(rect,display:false) }
            if let host = panel.contentView?.subviews.first {
                host.setFrameOrigin(NSPoint(x: (width-host.frame.width)/2,y: panel.frame.height-host.frame.height))
            }
        }
    }
    static func contains(_ p:NSPoint, in frame:NSRect) -> Bool {
        p.x >= frame.minX && p.x <= frame.maxX && p.y >= frame.minY && p.y <= frame.maxY
    }
    private var underPointer:Bool {
        let width = layout.open ? layout.width+6 : layout.capWidth
        let height = layout.open ? layout.height+3 : layout.top+2
        let frame = NSRect(x:center-width/2,y:ceiling-height,width:width,height:height)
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
                hoverTick()
            }
            delayed = work
            DispatchQueue.main.asyncAfter(deadline: .now()+(prefs.object(forKey:"hintDelay") as? Double ?? 0.22),execute: work)
        } else { dismissLater(0.11) }
    }
    func show(peek: Bool = false) {
        if !peek { songTimer?.cancel() }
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
            if self.layout.seeking || self.layout.dropActive { self.dismissLater(0.2); return }
            self.pointerInside = false
            self.songTimer?.cancel()
            self.lastDismissal = ProcessInfo.processInfo.systemUptime
            if self.player.demo { self.player.preview(false) }
            self.layout.timerOpen = false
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
        DispatchQueue.main.asyncAfter(deadline: .now()+(motion ? 0.20 : 0),execute: work)
    }
    func menuWillOpen(_ menu: NSMenu) {
        focusItem.state = focus ? .on : .off
        outputsItem.submenu = outputMenu()
        alignmentItem.submenu = calibrationMenu()
        songsItem.state = prefs.bool(forKey:"disableSongs") ? .off : .on
        lyricsItem.state = prefs.bool(forKey:"lyricsAllowed") ? .on : .off
        lyricsItem.title = lyricsItem.state == .on ? "Allow LRCLIB Lyrics" : "Lyrics via LRCLIB…"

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
        let d = prefs
        d.set(!d.bool(forKey:"disableSongs"),forKey:"disableSongs")
        songTimer?.cancel()
    }
    @objc func toggleLyrics() {
        let d = prefs
        if d.bool(forKey:"lyricsAllowed") {
            d.set(false,forKey:"lyricsAllowed")
            layout.lines = false
        } else {
            show()
            layout.lines = true
            dismissLater(8)
        }
    }

    @objc func preview() {
        player.preview(!player.demo)
        show()
        dismissLater(player.demo ? 7 : 1)
        if player.demo {
            previewTimeout?.cancel()
            let end = DispatchWorkItem { [weak self] in
                guard let self, self.player.demo, !self.layout.pinned else { return }
                self.player.preview(false)
            }
            previewTimeout = end
            DispatchQueue.main.asyncAfter(deadline:.now()+7,execute:end)
        }
    }
    @objc func pin() {
        Touch.tick()
        layout.pinned.toggle()
        if layout.pinned { show() } else { dismissLater(0.3) }
    }
    @objc func hide() {
        defer {
            if let c = NSApp.delegate as? Controller {
                c.m.objectWillChange.send()
                c.layout()
            }
        }
        if hidden { show(); dismissLater(2) }
        else {
            delayed?.cancel()
            pointerInside = false
            if player.demo { player.preview(false) }
            hidden = true
            layout.peek = false
            layout.pinned = false
            layout.open = false
            panel.orderOut(nil)
        }
    }
    func stop() {
        hidden = true
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        recovery?.cancel()
        for task in [delayed,resize,noticeTimer,songTimer,previewTimeout] { task?.cancel() }
        observers.removeAll()
        observation = nil
        audio.stop()
        panel.orderOut(nil)
        panel.contentView = nil
        if player.demo { player.preview(false) }
    }
}
extension Controller {
    func syncNotch() {
        if prefs.bool(forKey:"islandEnabled") && !m.shielded && !Session.safe {
            if notch == nil {
                importIslandPreferences()
                notch = NotchController(player:m.player)
                notch?.start()
            }
        } else {
            notch?.stop()
            notch = nil
        }
    }
}

extension Controller {
    func importIslandPreferences() {
        guard prefs.bool(forKey:"islandEnabled"), !prefs.bool(forKey:"importedCadence") else { return }
        let keys = ["focus","fineVolume","totalTime","disableSongs"]
        let existing = prefs.persistentDomain(forName:"local.cadence.notch") ?? [:]
        for (key,value) in existing where keys.contains(key) || key.hasPrefix("device.") || key.hasPrefix("alignment.") {
            if prefs.object(forKey:key) == nil { prefs.set(value,forKey:key) }
        }
        prefs.set(true,forKey:"importedCadence")
    }
}
