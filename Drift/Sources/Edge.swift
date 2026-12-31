import SwiftUI
import Carbon
extension Controller {
    var automatic:Bool { !prefs.bool(forKey:"stay") }
    func observeEdge() {
        let mask:NSEvent.EventTypeMask = [.mouseMoved,.leftMouseDragged]
        NSEvent.addGlobalMonitorForEvents(matching:mask) { [weak self] _ in self?.checkPointer() }
        NSEvent.addLocalMonitorForEvents(matching:mask) { [weak self] event in self?.checkPointer(); return event }
        updateEdgeTimer()
    }
    func updateEdgeTimer() {
        guard !hidden && (automatic || preview.isVisible) && shields.subtracting(["presentation"]).isEmpty else {
            edgeCheck?.invalidate()
            edgeCheck = nil
            return
        }
        guard edgeCheck == nil else { return }
        // Some system surfaces consume mouse-moved events at the physical edge.
        edgeCheck = Timer.scheduledTimer(withTimeInterval:0.22,repeats:true) { [weak self] _ in MainActor.assumeIsolated {
            guard let self, !self.hidden, self.automatic || self.preview.isVisible else { return }
            self.checkPointer()
        } }
        edgeCheck?.tolerance = 0.025
    }
    func checkPointer() {
        #if DEBUG
        if let point = simulatedPointer { checkPointer(at:point); return }
        #endif
        checkPointer(at:NSEvent.mouseLocation)
    }
    func checkPointer(at point:NSPoint) {
        guard !standalone, !hidden, !workBounds.isEmpty else { return }
        if !secondaryEdges.isEmpty, settings == nil, !panel.isVisible,
           let target = secondaryEdges.first(where:{ rect in
               rect.contains(point) && abs(point.x-rect.midX) < min(bar.frame.width/2,rect.width/2)
                   && (top ? rect.maxY-point.y <= 4 : point.y-rect.minY <= 4)
           }) {
            endPreview()
            displayBounds = target
            layout()
            showFor(seconds:0.3)
            return
        }
        let f = workBounds
        let centered = point.x >= bar.frame.minX && point.x <= bar.frame.maxX
        let hit = centered && (top ? abs(point.y-f.maxY) <= 10 || abs(point.y-displayBounds.maxY) <= 5 :
            abs(point.y-f.minY) <= 12 || abs(point.y-displayBounds.minY) <= 5)
        let inBar = bar.frame.insetBy(dx:-4,dy:-3).contains(point)
        let bridge = centered && (top ? point.y >= f.maxY && point.y <= displayBounds.maxY :
            point.y >= displayBounds.minY && point.y <= f.minY)
        if top, let notch, !notch.hidden, notch.panel.isVisible,
           notch.panel.frame.contains(point) && (folded || !inBar) { return }
        if folded {
            if hit || (bar.isVisible && inBar) {
                showFor(seconds:0)
                hoverTick()
            }
            return
        }
        if preview.isVisible {
            if (hoveringTile && inBar) || preview.frame.insetBy(dx:-5,dy:-4).contains(point) { previewDismiss?.cancel(); previewDismiss = nil }
            else if previewDismiss == nil {
                let item = DispatchWorkItem { [weak self] in self?.endPreview() }
                previewDismiss = item
                DispatchQueue.main.asyncAfter(deadline:.now()+0.19,execute:item)
            }
        }
        if settings != nil || panel.isVisible || !automatic || inBar || bridge || hit ||
            (preview.isVisible && preview.frame.insetBy(dx:-8,dy:-8).contains(point)) ||
            ProcessInfo.processInfo.systemUptime < holdUntil {
            cancelHide()
        } else if retract == nil {
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.checkPointer()
                if self.retract != nil { self.fold() }
            }
            retract = item
            DispatchQueue.main.asyncAfter(deadline:.now()+(prefs.object(forKey:"hideDelay") as? Double ?? 0.12),execute:item)
        }
    }
    func cancelHide() {
        retract?.cancel()
        retract = nil
    }
    func fold() {
        cancelHide()
        guard settings == nil, automatic, !panel.isVisible, !hidden, !folded else { return }
        folded = true
        setupSampling()
        generation += 1
        let token = generation
        m.player.visible = false
        endPreview()
        bar.ignoresMouseEvents = true
        m.tucked = true
        let finish = DispatchWorkItem { [weak self] in
            guard let self, self.folded, self.generation == token else { return }
            self.bar.orderOut(nil)
        }
        hideFinish = finish
        DispatchQueue.main.asyncAfter(deadline:.now()+(motion ? 0.12 : 0),execute:finish)
        menu()
    }
    func showFor(seconds:TimeInterval) {
        hidden = false
        holdUntil = ProcessInfo.processInfo.systemUptime + seconds
        reveal()
    }
    func reveal() {
        guard !hidden else { return }
        cancelHide()
        generation += 1
        hideFinish?.cancel()
        hideFinish = nil
        let wasFolded = folded
        folded = false
        if wasFolded && m.visible(.stats) { m.sample() }
        m.player.visible = true
        bar.ignoresMouseEvents = false
        bar.orderFrontRegardless()
        setupSampling()
        m.tucked = false
        if wasFolded { menu() }
    }
    @objc func autoHide() {
        prefs.set(automatic,forKey:"stay")
        hidden = false
        reveal()
        checkPointer()
        menu()
    }
    @objc func haptics() { prefs.set(!prefs.bool(forKey:"silentTouch"),forKey:"silentTouch"); pulse(); menu() }
    @objc func calm() { prefs.set(!prefs.bool(forKey:"calm"),forKey:"calm"); m.objectWillChange.send(); menu() }
    @objc func clips() { display(.clips) }
    @objc func mission() { m.close(); workspace.open(URL(fileURLWithPath:"/System/Applications/Mission Control.app")) }
    func applicationWillTerminate(_ notification: Notification) {
        if let spaceKey { UnregisterEventHotKey(spaceKey) }
        SpotlightKey.restore()
        notch?.stop()
        m.player.stop()
        if Dock.active { _ = Dock.restore() }
    }
}
