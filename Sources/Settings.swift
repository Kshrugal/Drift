import SwiftUI

enum Preference:String {
    case noCPU, noRAM, onlyPins, noFiles, stay, noHints, noZoom, silentTouch, calm, quietHover, liveFrames, alternateKey, restoreTimer, islandEnabled, duplicatePlayer, disableSongs, disableDrop
    var inverted:Bool {
        switch self {
        case .noCPU, .noRAM, .onlyPins, .noFiles, .stay, .noHints, .noZoom, .silentTouch, .quietHover, .duplicatePlayer, .disableSongs, .disableDrop: return true
        default: return false
        }
    }
    var enabled:Bool {
        get { prefs.bool(forKey:rawValue) != inverted }
        nonmutating set { prefs.set(newValue != inverted,forKey:rawValue) }
    }
}

struct PreferencesView:View {
    @ObservedObject var m:Model
    let controller:Controller
    @State var tab = 0
    @State var revision = 0
    @State private var prior:LayoutSnapshot?
    var body:some View {
        VStack(spacing:16) {
            Picker("Section",selection:$tab) {
                Text("Appearance").tag(0)
                Text("Widgets").tag(1)
                Text("Behavior").tag(2)
                Text("Island").tag(3)
                Text("Privacy").tag(4)
                Text("Health").tag(5)
            }.labelsHidden().pickerStyle(.segmented).controlSize(.regular)
            Group {
                switch tab {
                case 1: widgets
                case 2: behavior
                case 3: island
                case 5: Health(c:controller,player:m.player)
                case 4: AccessSettings(m:m,shelf:m.shelf,c:controller)
                default: appearance
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            Divider()
            HStack {
                if tab < 2 {
                    Button(tab == 0 ? "Reset Appearance" : "Reset Widgets") {
                        if tab == 0 {
                            var s = Skin()
                            s.order = m.skin.order
                            s.suppressed = m.skin.suppressed
                            m.skin = s
                        } else {
                            for key in ["noClock","noClips","noRAM","noCPU"] { prefs.removeObject(forKey:key) }
                            m.skin.suppressed = []
                            m.skin.order = Widget.allCases
                        }
                    }
                }
                Spacer()
                if tab < 2, let prior {
                    Button("Undo layout") { prior.restore(m); revision += 1 }.keyboardShortcut("z")
                }
                Text("Autosaved").font(.caption).foregroundStyle(.secondary)
                Button("Done") { controller.settings?.close() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:560,height:548)
        .background(Color(nsColor:.windowBackgroundColor))
        .onAppear { prior = LayoutSnapshot(m) }
        .onChange(of:tab) { m.editing = tab == 1; controller.endPreview() }
    }
    func slider(_ name:String,_ binding:Binding<Double>,_ range:ClosedRange<Double>,_ step:Double,_ unit:String) -> some View {
        HStack(spacing:15) {
            Text(name).frame(width:115,alignment:.leading)
            Slider(value:binding,in:range,step:step)
            Text("\(Int((binding.wrappedValue*(unit == "%" ? 100 : 1)).rounded()))\(unit)").monospacedDigit().frame(width:55,alignment:.trailing)
        }
    }
    func colors(_ title:String,_ key:WritableKeyPath<Skin,RGB>) -> some View {
        ColorPicker(title,selection:Binding(get:{m.skin[keyPath:key].color},set:{m.skin[keyPath:key] = RGB($0)}),supportsOpacity:false)
    }
    var appearance:some View {
        VStack(alignment:.leading,spacing:13) {
            Picker("Background",selection:Binding(get:{m.skin.followsBackdrop},set:{m.skin.adaptive = $0})) {
                Text("Adaptive glass").tag(true)
                Text("Custom tint").tag(false)
            }.pickerStyle(.segmented)
            Text(m.skin.followsBackdrop ? "Glass picks up colors from the windows and wallpaper behind the bar." : "Use a fixed color and adjust how much shows through.").font(.callout).foregroundStyle(.secondary)
            Divider()
            slider("Bar size",$m.skin.size,0.7...1.45,0.05,"%")
            slider("Widget spacing",$m.skin.gap,0...26,1," pt")
            slider("Icon spacing",$m.skin.iconGap,0...14,1," pt")
            slider(m.skin.followsBackdrop ? "Tint strength" : "Glass opacity",$m.skin.alpha,0.05...1,0.01,"%")
            Divider()
            HStack { colors("Tint",\.tint); Spacer(); colors("Accent",\.accent) }
            HStack(spacing:10) {
                ForEach(["Graphite","Ocean","Plum","Frost"],id:\.self) { name in
                    Button(name) {
                        switch name {
                        case "Ocean":m.skin.tint = RGB(0.02,0.15,0.26); m.skin.accent = RGB(0.32,0.84,1)
                        case "Plum":m.skin.tint = RGB(0.22,0.09,0.24); m.skin.accent = RGB(1,0.66,0.81)
                        case "Frost":m.skin.tint = RGB(0.91,0.95,1); m.skin.accent = RGB(0.12,0.34,0.81)
                        default:m.skin.tint = Skin().tint; m.skin.accent = Skin().accent
                        }
                    }
                }
            }
            HStack {
                Text("Layouts").foregroundStyle(.secondary)
                ForEach(["Essential","Focus","Studio"],id:\.self) { name in
                    Button(name) { prior = LayoutSnapshot(m); m.preset(name) }
                }
                Spacer()
                Button("Export…") {
                    let save = NSSavePanel()
                    save.nameFieldStringValue = "Drift appearance.json"
                    if save.runModal() == .OK, let url = save.url {
                        do { try JSONEncoder().encode(m.skin).write(to:url,options:.atomic) }
                        catch { NSApp.presentError(error) }
                    }
                }
            }.font(.callout).foregroundStyle(.secondary)
        }
    }
    var widgets:some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Arrange widgets").font(.title2.bold())
            Text("Drag widgets directly on the bar or drag the rows below.").foregroundStyle(.secondary)
            List {
                ForEach(m.skin.order) { w in
                    HStack(spacing:12) {
                        Image(systemName:"line.3.horizontal").foregroundStyle(.secondary)
                        Image(systemName:w.icon).frame(width:22).foregroundStyle(Color.accentColor)
                        Text(w == .launch ? "Search" : w.rawValue)
                        Spacer()
                        Button { m.shift(w,-1) } label: { Image(systemName:"chevron.up") }.disabled(w == m.skin.order.first).accessibilityLabel("Move "+w.rawValue+" left").buttonStyle(.borderless)
                        Button { m.shift(w,1) } label: { Image(systemName:"chevron.down") }.disabled(w == m.skin.order.last).accessibilityLabel("Move "+w.rawValue+" right").buttonStyle(.borderless)
                        Toggle(w.rawValue,isOn:Binding(get:{m.visible(w)},set:{m.setVisible(w,$0)})).labelsHidden().toggleStyle(.switch)
                            .disabled(m.visible(w) && m.skin.order.filter(m.visible).count == 1)
                    }.frame(height:32).contentShape(Rectangle())
                }.onMove { source,at in m.skin.order.move(fromOffsets:source,toOffset:at) }
            }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius:12))
            HStack(spacing:18) {
                option("CPU",.noCPU).disabled(prefs.bool(forKey:"noRAM") && m.visible(.stats))
                option("Memory",.noRAM).disabled(prefs.bool(forKey:"noCPU") && m.visible(.stats))
                option("Show unpinned running apps",.onlyPins)
            }.id(revision)
        }
    }
    func option(_ name:String,_ key:Preference) -> some View {
        Toggle(name,isOn:Binding(get:{key.enabled},set:{ value in
            key.enabled = value
            if key == .islandEnabled { controller.syncNotch() }
            if key == .restoreTimer { m.saveTimer() }
            if key == .alternateKey { controller.rebind() }
            if key == .disableDrop && !value { controller.notch?.layout.staged = [] }
            if key == .calm { controller.notch?.refreshStyle() }
            controller.menu()
            controller.endPreview()
            controller.layout()
            pulse(.levelChange)
            revision += 1
            m.objectWillChange.send()
        }))
    }
    func choice(_ title:String,_ key:String,_ values:[Double],_ fallback:Double,_ suffix:String) -> some View {
        Picker(title,selection:Binding(get:{prefs.object(forKey:key) as? Double ?? fallback},set:{ n in
            prefs.set(n,forKey:key)
            controller.setupSampling()
            controller.layout()
            controller.menu()
            pulse(.levelChange)
            revision += 1
        })) {
            ForEach(values,id:\.self) { n in Text(n == 0 ? "Instant" : n.formatted()+suffix).tag(n) }
        }.pickerStyle(.menu)
    }
    var behavior:some View {
        VStack(alignment:.leading,spacing:13) {
            Text("Search").font(.headline)
            Toggle("Use ⌘Space for Drift search",isOn:Binding(get:{m.spaceActive},set:{ _ in controller.toggleSpace() }))
            option("Search Desktop, Documents and Downloads",.noFiles)
            Divider()
            Text("Interaction").font(.headline)
            Grid(alignment:.leading,horizontalSpacing:32,verticalSpacing:12) {
                GridRow {
                    option("Automatically hide the bar",.stay)
                    option("Hover cards",.noHints)
                }
                GridRow {
                    option("Magnify icons",.noZoom)
                    option("Haptic feedback",.silentTouch)
                }
                GridRow {
                    option("Reduce motion",.calm)
                    option("Hover haptics",.quietHover).disabled(prefs.bool(forKey:"silentTouch"))
                }
            }
            Divider()
            Grid(alignment:.leading,horizontalSpacing:20,verticalSpacing:12) {
                GridRow {
                    choice("Hide delay","hideDelay",[0,0.12,0.35,0.68],0.12," s")
                    choice("Hover delay","hintDelay",[0.12,0.22,0.5],0.22," s")
                }
                GridRow {
                    choice("App limit","appLimit",[5,8,12,15,20],15,"")
                    choice("Stats refresh","refreshSeconds",[1,2,5],2," s")
                }
            }
            HStack {
                Button(controller.top ? "Move bar to bottom" : "Move bar to top") { controller.move(); revision += 1 }
                Toggle("Previews",isOn:Binding(get:{prefs.bool(forKey:"previews")},set:{ _ in controller.togglePreviews(); revision += 1 }))
                if prefs.bool(forKey:"previews") { option("Refresh live",.liveFrames) } else if !CGPreflightScreenCaptureAccess() { Text("Screen Recording required").font(.caption).foregroundStyle(.secondary) }
            }
            HStack {
                option("Use ⌃⇧Space fallback",.alternateKey)
                option("Resume timer on launch",.restoreTimer)
            }
            Text("Search · "+controller.searchShortcut+"    Turn off ⌘Space to restore Spotlight.").font(.callout).foregroundStyle(.secondary)
        }.id(revision)
    }
    var island:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                Image(systemName:"water.waves").font(.title).foregroundStyle(m.skin.accent.color)
                VStack(alignment:.leading,spacing:3) {
                    Text("Dynamic Island").font(.title2.bold())
                    Text("Expands from the camera using the bar’s accent.").foregroundStyle(.secondary)
                }
                Spacer()
                option("Enable",.islandEnabled).toggleStyle(.switch)
            }
            Divider()
            if !NSRunningApplication.runningApplications(withBundleIdentifier:"local.cadence.notch").isEmpty {
                Text("Quit standalone Cadence to prevent overlapping controls.").foregroundStyle(.orange)
            }
            Group {
                Picker("Island size",selection:Binding(get:{prefs.double(forKey:"islandScale")},set:{ value in
                    prefs.set(value,forKey:"islandScale")
                    controller.notch?.refreshStyle()
                    controller.notch?.show()
                    controller.notch?.dismissLater(3)
                    revision += 1
                })) {
                    Text("Match bar").tag(0.0)
                    Text("Small").tag(0.9)
                    Text("Medium").tag(1.0)
                    Text("Large").tag(1.14)
                }.pickerStyle(.segmented)
                HStack(spacing:24) {
                    option("Compact Home on bar",.duplicatePlayer)
                    option("Show track changes",.disableSongs)
                }
                option("File shelf · drop on island, expires after 15 min",.disableDrop)
                Toggle("Click to expand",isOn:Binding(get:{controller.notch?.focus ?? false},set:{_ in controller.notch?.toggleFocus(); revision += 1}))
                Text("Disables hover and automatic track previews. Click the cover or wave to expand the island.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Divider()
                HStack {
                    Button("Show island") { controller.notch?.show(); controller.notch?.dismissLater(5) }
                    Button(m.player.demo ? "End preview" : "Silent preview") { controller.notch?.preview(); revision += 1 }
                    Button("Audio output") { controller.notch?.show(); controller.notch?.presentOutputs() }
                }
                Text("Swipe sideways to skip, scroll to adjust volume, or click the track title to copy it. Hover delay, motion and haptics follow Behavior settings.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Text("Lyrics require opt-in. Headphone details may require Bluetooth access.").font(.caption).foregroundStyle(.secondary)
            }.disabled(controller.notch == nil)
        }.id(revision)
    }

}

extension Controller {
    @objc func openSettings() {
        m.close()
        showFor(seconds:0)
        if settings == nil {
            let area = NSScreen.main?.visibleFrame.size ?? CGSize(width:560,height:600)
            let z = min(1,area.width/560,(area.height-36)/548)
            let w = NSWindow(contentRect:NSRect(x:0,y:0,width:560*z,height:548*z),styleMask:[.titled,.closable],backing:.buffered,defer:false)
            w.isReleasedWhenClosed = false
            w.title = "Drift Settings"
            w.contentView = NSHostingView(rootView:FitSurface(size:CGSize(width:560,height:548)) { PreferencesView(m:self.m,controller:self) })
            w.center()
            w.delegate = self
            settings = w
        }
        NSApp.activate(ignoringOtherApps:true)
        settings?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification:Notification) {
        guard let w = notification.object as? NSWindow,w === settings else { return }
        m.editing = false
        settings = nil
        DispatchQueue.main.async { self.checkPointer() }
    }
}
