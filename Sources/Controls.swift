import AppKit

struct AlignmentSettings {
    var horizontal = 0
    var width = 0
    var height = 0

    init(_ saved:[String:Int] = [:]) {
        horizontal = max(-16,min(16,saved["x"] ?? 0))
        width = max(-24,min(40,saved["width"] ?? 0))
        height = max(-4,min(12,saved["height"] ?? 0))
    }
    var saved:[String:Int] { ["x":horizontal,"width":width,"height":height] }
}

extension Controller {
    func outputMenu() -> NSMenu {
        let menu = NSMenu()
        if player.demo {
            menu.addItem(withTitle:"Silent Preview",action:nil,keyEquivalent:"")
            menu.addItem(withTitle:"Exit Preview to Switch Outputs",action:#selector(preview),keyEquivalent:"").target = self
            return menu
        }
        let selected = audio.current
        menu.addItem(withTitle:"Sound Output",action:nil,keyEquivalent:"")
        for output in audio.available() {
            let item = menu.addItem(withTitle:output.name,action:#selector(chooseOutput(_:)),keyEquivalent:"")
            item.representedObject = output
            item.target = self
            item.state = output.uid == selected?.uid ? .on : .off
            item.image = NSImage(systemSymbolName:output.icon,accessibilityDescription:nil)
            item.toolTip = output.format
        }
        if let output = selected {
            menu.addItem(.separator())
            menu.addItem(withTitle:output.name,action:nil,keyEquivalent:"")
            if !output.format.isEmpty { menu.addItem(withTitle:output.format,action:nil,keyEquivalent:"") }
            menu.addItem(withTitle:"Show Output Details",action:#selector(outputInfo),keyEquivalent:"").target = self
            menu.addItem(.separator())
            for (label,key) in [("Fine Volume","fine"),("Volume Gestures","gestures"),("Show on Connect","announce")] {
                let item = menu.addItem(withTitle:label,action:#selector(changePreference(_:)),keyEquivalent:"")
                item.target = self
                item.representedObject = key
                item.identifier = NSUserInterfaceItemIdentifier(output.uid)
                item.state = output.preference(key) ? .on : .off
            }
        } else { menu.addItem(withTitle:"No active output",action:nil,keyEquivalent:"") }
        return menu
    }

    @objc func chooseOutput(_ item:NSMenuItem) {
        guard !player.demo,let output = item.representedObject as? OutputDevice else { return }
        Touch.tick()
        if audio.current?.uid == output.uid { outputInfo(); return }
        audio.select(output) { [weak self] ok in
            guard let self else { return }
            self.refreshPreferences()
            if !ok { self.notify(.output("exclamationmark.triangle","Output unavailable","Try again"),seconds:2) }
            else if !self.announce || self.focus { self.outputInfo() }
        }
    }
    @objc func changePreference(_ item:NSMenuItem) {
        guard let key = item.representedObject as? String,let current = audio.current,
              current.uid == item.identifier?.rawValue else { return }
        current.toggle(key)
        refreshPreferences()
        Touch.tick()
    }
    func refreshPreferences() {
        let output = audio.current
        fine = output?.preference("fine") ?? false
        gesturesEnabled = output?.preference("gestures") ?? true
        announce = output?.preference("announce") ?? true
        gestures = GestureFilter()
    }
    func presentOutputs() {
        guard let view = panel.contentView else { return }
        pickerOpen = true
        delayed?.cancel()
        Touch.tick()
        let menu = outputMenu()
        menu.popUp(positioning:nil,at:NSPoint(x:view.bounds.midX+35,y:view.bounds.maxY-layout.top-4),in:view)
        pickerOpen = false
        pointerInside = false
        checkPointer()
        dismissLater(0.35)
    }
    @objc func toggleFocus() {
        delayed?.cancel()
        pointerInside = false
        focus.toggle()
        UserDefaults.standard.set(focus,forKey:"focus")
        songTimer?.cancel()
        if focus {
            layout.pinned = false
            layout.open = false
            layout.peek = false
            shrink()
        }
        Touch.tick()
    }
    func calibrationMenu() -> NSMenu {
        let menu = NSMenu()
        let current = alignment
        for (title,key,value,range) in [
            ("Center","x",current.horizontal,Array(stride(from:-16,through:16,by:2))),
            ("Notch width","width",current.width,Array(stride(from:-24,through:40,by:4))),
            ("Notch height","height",current.height,Array(-4...12))] {
            let sub = NSMenu()
            menu.addItem(withTitle:title,action:nil,keyEquivalent:"").submenu = sub
            for n in range {
                let label = n == 0 ? "Automatic" : String(format:"%+d pt",n)
                let item = sub.addItem(withTitle:label,action:#selector(calibrate(_:)),keyEquivalent:"")
                item.target = self
                item.representedObject = key
                item.tag = n
                item.state = value == n ? .on : .off
            }
        }
        menu.addItem(.separator())
        menu.addItem(withTitle:"Reset This Display",action:#selector(calibrate(_:)),keyEquivalent:"").target = self
        return menu
    }
    @objc func calibrate(_ item:NSMenuItem) {
        var saved = alignment.saved
        if let key = item.representedObject as? String { saved[key] = item.tag }
        else { saved = [:] }
        UserDefaults.standard.set(saved,forKey:displayKey)
        configure()
        Touch.tick()
    }
    var alignment:AlignmentSettings {
        AlignmentSettings(UserDefaults.standard.dictionary(forKey:displayKey) as? [String:Int] ?? [:])
    }
}
