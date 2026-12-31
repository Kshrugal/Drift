import SwiftUI
import ScreenCaptureKit

struct WindowCard:Identifiable {
    var id: CGWindowID
    var title:String
    var image:CGImage
    var target: Choice
}

@MainActor class PreviewStore:ObservableObject {
    @Published var cards = [WindowCard]()
    var job:Task<Void,Never>?
    func cancel() {
        job?.cancel()
        job = nil
        cards = []
    }
    func start(_ entry:Entry, ready:@escaping @MainActor ()->Void) {
        cancel()
        guard let app = entry.running, CGPreflightScreenCaptureAccess() else { return }
        let live = prefs.bool(forKey:"liveFrames")
        job = Task { @MainActor in
            do {
                while !Task.isCancelled {
                guard CGPreflightScreenCaptureAccess() else { cards = []; ready(); return }
                let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
                let windows = content.windows.filter {
                    $0.owningApplication?.processID == app.processIdentifier && $0.windowLayer == 0 && $0.frame.width > 80 && $0.frame.height > 50
                }.prefix(3)
                guard !Task.isCancelled else { return }
                guard !windows.isEmpty else { cards = []; ready(); return }

                    var next = [WindowCard]()
                    for w in windows {
                        try Task.checkCancellation()
                        let config = SCStreamConfiguration()
                        config.width = 440
                        config.height = min(900,max(2,Int(440*w.frame.height/w.frame.width)))
                        config.showsCursor = false
                        config.ignoreShadowsSingleWindow = true
                        let filter = SCContentFilter(desktopIndependentWindow:w)
                        guard let img = try? await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config) else { continue }
                        let title = w.title ?? ""
                        let row = Choice(id:String(w.windowID),app:entry,detail:title)
                        next.append(WindowCard(id:w.windowID,title:title.isEmpty ? entry.name : title,image:img,target:row))
                    }
                    try Task.checkCancellation()
                    let first = cards.count != next.count
                    cards = next
                    if first || next.isEmpty { ready() }
                    if next.isEmpty || !live { break }
                    try await Task.sleep(nanoseconds:450_000_000)
                }
            } catch {
                guard !Task.isCancelled else { return }
                cards = []
                ready()
            }
        }
    }
}
struct Previews: View {
    @ObservedObject var store:PreviewStore
    let dismiss:()->Void
    var body: some View {
        HStack(spacing:10) {
            ForEach(store.cards) { card in
                Button {
                    pulse()
                    dismiss()
                    card.target.activatePreview()
                } label: {
                    VStack(alignment:.leading,spacing:8) {
                        Image(decorative:card.image,scale:2).resizable().scaledToFit().frame(width:212,height:125)
                            .background(.black.opacity(0.25),in:RoundedRectangle(cornerRadius:10)).clipShape(RoundedRectangle(cornerRadius:10))
                        Text(card.title).lineLimit(1).font(.caption.bold()).frame(width:212,alignment:.leading)
                    }
                }.buttonStyle(Bounce()).help("Activate app or matching window")
            }
        }.padding(14).glass().padding(10)
    }
}
extension Controller {
    func hover(_ entry:Entry?, x:CGFloat) {
        hoverWork?.cancel()
        hoveringTile = entry != nil
        guard let entry else {
            if !preview.isVisible { endPreview() }
            checkPointer()
            return
        }
        endPreview()
        guard !m.editing, !panel.isVisible, !folded else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.bar.isVisible, !self.panel.isVisible else { return }
            if !prefs.bool(forKey:"noHints") {
                let running = entry.running != nil
                let pin = self.m.pins.contains(entry.id)
                self.pop(Tip(icon:running ? "circle.fill" : "app",title:entry.name,subtitle:(running ? "Running" : "Open app") + (pin ? "  ·  Pinned" : "")),at:x)
            }
            guard !self.m.shielded, !Session.safe, prefs.bool(forKey:"previews") else { return }
            self.previewStore.start(entry) { [weak self] in
                guard let self else { return }
                let n = self.previewStore.cards.count
                guard n > 0 else { self.endPreview(); return }
                let width = CGFloat(n*222+38)
                let content = Previews(store:self.previewStore) { [weak self] in self?.endPreview() }.driftSurface(self.m.skin)
                self.preview.contentView = NSHostingView(rootView:FitSurface(size:CGSize(width:width,height:202)) { content })
                self.preview.setFrame(self.aligned(size:CGSize(width:width,height:202),padding:10,x:x,withinDock:false),display:true)
                self.preview.alphaValue = motion ? 0 : 1
                self.preview.orderFrontRegardless()
                self.updateEdgeTimer()
                self.preview.animator().alphaValue = 1
            }
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline:.now()+hintDelay,execute:work)
    }
    func endPreview() {
        previewDismiss?.cancel(); previewDismiss = nil
        hoverWork?.cancel()
        showingHardware = false
        preview.orderOut(nil)
        preview.contentView = nil
        previewStore.cancel()
        updateEdgeTimer()
    }
    @objc func togglePreviews() {
        if prefs.bool(forKey:"previews") {
            prefs.set(false,forKey:"previews")
            endPreview()
        } else {
            let allowed = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
            prefs.set(allowed,forKey:"previews")
            if !allowed {
                    workspace.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
        }
        menu()
    }
}

extension Choice {
    func activatePreview() {
        guard !detail.isEmpty, AXIsProcessTrusted(), let pid = app.running?.processIdentifier else { app.open(); return }
        let name = detail, entry = app
        DispatchQueue.global(qos:.userInitiated).async {
            let ax = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(ax,0.1)
            let windows = attribute(ax,kAXWindowsAttribute) as? [AXUIElement] ?? []
            let matches = windows.filter {
                AXUIElementSetMessagingTimeout($0,0.06)
                return attribute($0,kAXTitleAttribute) as? String == name
            }
            DispatchQueue.main.async {
                guard entry.running?.processIdentifier == pid else { return }
                entry.open()
            }
            if matches.count == 1 {
                AXUIElementSetAttributeValue(matches[0],kAXMinimizedAttribute as CFString,kCFBooleanFalse)
                AXUIElementPerformAction(matches[0],kAXRaiseAction as CFString)
                AXUIElementSetAttributeValue(matches[0],kAXMainAttribute as CFString,kCFBooleanTrue)
            }
        }
    }
}
