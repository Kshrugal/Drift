import SwiftUI
import AppKit

let mint = Color(red:0.51,green:0.96,blue:0.81)
extension View {
    func glass(_ radius:CGFloat = 24) -> some View {
        modifier(Glass(radius:radius))
    }
}
struct AppIcon: View {
    let app: Entry
    private static let icons:NSCache<NSString,NSImage> = {
        let cache = NSCache<NSString,NSImage>()
        cache.countLimit = 48
        return cache
    }()
    private var icon:NSImage {
        let key = app.id as NSString
        if let value = Self.icons.object(forKey:key) { return value }
        let value = workspace.icon(forFile:app.id)
        Self.icons.setObject(value,forKey:key)
        return value
    }
    var body: some View {
        Image(nsImage:icon).resizable().frame(width:36,height:36)
    }
}
struct Tile: View {
    @ObservedObject var m: Model
    let app: Entry
    @State var over = false
    @State var bounce = false
    var body: some View {
        Button {
            pulse(.generic)
            m.close()
            bounce = true
            DispatchQueue.main.asyncAfter(deadline:.now()+0.14) { bounce = false }
            app.open()
        } label: {
            AppIcon(app:app).scaleEffect(over && motion && !prefs.bool(forKey:"noZoom") ? 1.22 : 1).offset(y:(bounce && motion ? -11 : over && motion && !prefs.bool(forKey:"noZoom") ? -6 : -1) * (prefs.bool(forKey:"top") ? -1 : 1))
                .frame(width:40,height:48)
                .overlay(alignment:.bottom) {
                    if m.running.contains(where:{$0.id == app.id}) {
                        Capsule().fill(m.active == app.id ? m.skin.accent.color : .primary.opacity(0.6))
                            .frame(width:m.active == app.id ? 13 : 4,height:3).padding(.bottom,2)
                    }
                }.contentShape(Rectangle())
        }.onHover { inside in
            over = inside
            m.hover(inside ? app : nil,m.anchor(app.id)?.midX ?? NSEvent.mouseLocation.x)
        }.animation(snap,value:over).animation(snap,value:bounce)
        .accessibilityLabel(app.name).accessibilityValue(m.active == app.id ? "Active" : m.running.contains(where:{$0.id == app.id}) ? "Running" : "Closed")
        .draggable(app.url)
        .dropDestination(for:URL.self) { urls,_ in
            guard let url = urls.first else { return false }
            return m.movePin(url,before:app)
        }
        .contextMenu {
            Button(m.pins.contains(app.id) ? "Unpin" : "Pin") { m.pin(app) }
            if m.pins.contains(app.id), m.pins.first != app.id {
                Button("Move to First") { m.pins = [app.id] + m.pins.filter { $0 != app.id }; pulse() }
            }
            Button("Show in Finder") { workspace.activateFileViewerSelecting([app.url]) }
            if let running = app.running {
                Button(running.isHidden ? "Show" : "Hide") { if running.isHidden { app.open() } else { running.hide() } }
                if running.bundleIdentifier != "com.apple.finder" { Button("Quit "+app.name) { running.terminate() } }
            }
        }
    }
}
struct Bar: View {
    @ObservedObject var m: Model
    @Environment(\.colorScheme) private var systemScheme
    var body: some View {
        HStack(spacing:m.skin.gap) {
            ForEach(m.skin.order.filter(m.visible)) { w in
                widget(w).modifier(AnchorReader(m:m,key:w.id)).modifier(Movable(m:m,widget:w))
            }
        }.buttonStyle(Bounce()).fixedSize()
        .environment(\.skin,m.skin)
        .environment(\.colorScheme,m.skin.followsBackdrop ? systemScheme : (m.skin.light ? .light : .dark))
        .scaleEffect(m.scale).frame(maxWidth:.infinity,maxHeight:.infinity)
        .opacity(m.tucked ? 0 : 1)
        .offset(y:m.tucked && motion ? (prefs.bool(forKey:"top") ? -32 : 32) : 0)
        .animation(motion ? .easeOut(duration:m.tucked ? 0.10 : 0.17) : nil,value:m.tucked)
    }
    @ViewBuilder func widget(_ w:Widget) -> some View {
        switch w {
        case .launch:
            Button { m.launchFrom(.search,.launch) } label: {
                Image(systemName:"magnifyingglass").font(.system(size:18,weight:.semibold)).frame(width:48,height:48).glass(24)
            }.accessibilityLabel("Search").onHover { m.hint($0 ? .search : nil,m.anchor(Widget.launch.id)?.midX ?? NSEvent.mouseLocation.x) }
            .dropDestination(for:URL.self) { urls,_ in
                guard let url = urls.first else { return false }
                return m.movePin(url,before:nil)
            }
        case .apps:
            HStack(spacing:m.skin.iconGap) {
                ForEach(m.apps.prefix(m.limit)) { app in
                    Tile(m:m,app:app).modifier(AnchorReader(m:m,key:app.id)).transition(.scale.combined(with:.opacity))
                }
                Button { m.launchFrom(.windows,.apps) } label: {
                    Image(systemName:m.apps.count > m.limit || !m.missingPins.isEmpty ? "ellipsis" : "rectangle.on.rectangle")
                        .frame(width:34,height:44).contentShape(Rectangle())
                }.help("Switch  ⌃⌥W · Right-click for folder stack")
                .accessibilityLabel("Switch apps and windows")
                .contextMenu {
                    if !m.shielded { FolderStack() }
                    Button("Switch apps and windows") { m.launchFrom(.windows,.apps) }
                }
            }.padding(.horizontal,9).frame(height:52).glass(26).animation(snap,value:m.apps.map(\.id))
        case .home:
            Button { m.launchFrom(.home,.home) } label: {
                Island(player:m.player,compact:m.compactHome,remaining:m.completed ? 1 : m.remaining,time:m.completed ? "Done" : m.clock)
            }.onHover { m.hint($0 ? .music : nil,m.anchor(Widget.home.id)?.midX ?? NSEvent.mouseLocation.x) }
            .contextMenu {
                Button("Previous") { m.player.send(5) }
                Button("Play or Pause") { m.player.send(2) }
                Button("Next") { m.player.send(4) }
            }
        case .clips:
            Button { m.launchFrom(.clips,.clips) } label: {
                Image(systemName:"clipboard").font(.system(size:16,weight:.medium)).frame(width:44,height:44).glass(22)
            }.accessibilityLabel("Clipboard").onHover { m.hint($0 ? .clips : nil,m.anchor(Widget.clips.id)?.midX ?? NSEvent.mouseLocation.x) }
        case .stats:
                Button { m.openMonitor() } label: { Gauges(m:m) }
                    .onHover { m.hint($0 ? .system : nil,m.anchor(Widget.stats.id)?.midX ?? NSEvent.mouseLocation.x) }
        case .date:
            Button { pulse(.generic); m.close(); workspace.open(URL(fileURLWithPath:"/System/Applications/Calendar.app")) } label: {
                TimelineView(.everyMinute) { tick in VStack(spacing:2) {
                    Text(tick.date,format:.dateTime.hour().minute()).bold().monospacedDigit()
                    Text(tick.date,format:.dateTime.weekday().month().day()).font(.system(size:10,weight:.medium)).foregroundStyle(.primary.opacity(0.85))
                } }.frame(width:100,height:46).glass(23)
            }.onHover { m.hint($0 ? .calendar : nil,m.anchor(Widget.date.id)?.midX ?? NSEvent.mouseLocation.x) }
        }
    }
}
struct Home: View {
    var mint:Color { m.skin.accent.color }
    @ObservedObject var m: Model
    @State var draft = ""
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if !m.compactHome { Player(player:m.player) }
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text(Date.now,format:.dateTime.weekday(.wide).month(.wide).day()).foregroundStyle(.secondary)
                    Text(m.completed ? "Time’s up" : m.remaining > 0 ? m.clock : "Focus timer").font(.system(size:25,weight:.semibold,design:.rounded)).monospacedDigit()
                }
                Spacer()
                if m.completed { Button("Done") { m.completed = false } }
                else if m.remaining > 0 {
                    Button(m.paused ? "Resume" : "Pause") { m.pauseTimer() }
                    Button("+5m") { m.extendTimer() }.disabled(m.duration > 715*60)
                    Button("End") { m.start(0) }
                }
                else {
                    ForEach([5,25,50],id:\.self) { i in Button("\(i)m") { m.start(i) } }
                }
            }.buttonStyle(.bordered).controlSize(.large).padding(16)
            .background(mint.opacity(0.09),in:RoundedRectangle(cornerRadius:18))
            if m.shielded { Spacer(); Label("Tasks hidden during presentation",systemImage:"eye.slash"); Spacer() }
            else {
            HStack {
                Text("Tasks").font(.headline)
                if m.tasks.contains(where: { $0.done }) {
                    Button("Clear completed") { m.tasks.removeAll { $0.done } }.buttonStyle(.plain).foregroundStyle(mint)
                }
                Spacer()
                Text("\(m.tasks.filter { !$0.done }.count) remaining").foregroundStyle(.secondary)
            }
            HStack {
                Image(systemName:"plus").foregroundStyle(mint)
                TextField("Add a task and press Return",text:$draft).textFieldStyle(.plain).onSubmit {
                    let title = draft.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !title.isEmpty { m.tasks.insert(TaskItem(title:title),at:0); draft = "" }
                }
            }.padding(11).background(.primary.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
            ScrollView {
                VStack(spacing:10) {
                    ForEach($m.tasks) { $item in
                        HStack {
                            Button { pulse(.levelChange); item.done.toggle() } label: { Image(systemName:item.done ? "checkmark.circle.fill" : "circle").foregroundStyle(mint) }
                            Text(item.title).strikethrough(item.done).opacity(item.done ? 0.55 : 1)
                            Spacer()
                            Button { let id = item.id; m.tasks.removeAll { $0.id == id } } label: { Image(systemName:"xmark").foregroundStyle(.secondary) }
                        }
                    }
                }.buttonStyle(.plain).padding(.horizontal,4)
            }
            }
            Divider()
            MacLinks(close:m.close)
        }
    }
}
struct Results: View {
    @ObservedObject var m:Model
    var standalone = false
    @StateObject var files = FileLookup()
    @FocusState var focus:Bool
    @State var query = ""
    @State var selected:String?
    @State var rows:[Hit] = []
    @State var commandsFor:Hit?
    @State var commandIndex = 0
    @State var previewing:Hit?
    @State var navigated = false
    var index:Int { rows.firstIndex(where:{$0.id == selected}) ?? 0 }
    var current:Hit? { rows.indices.contains(index) ? rows[index] : nil }
    var accent:Color { m.skin.accent.color }
    func refresh(reset:Bool = false) {
        rows = m.hits(query,files:files.urls)
        if reset || !rows.contains(where:{$0.id == selected}) { selected = rows.first?.id }
        if reset { navigated = false }
        syncKeys()
    }
    func syncKeys() {
        m.actionsOpen = commandsFor != nil
        m.previewKey = previewing != nil
        m.allowSpacePreview = navigated && current?.canPreview == true && !m.actionsOpen
    }
    func back() {
        commandsFor = nil
        previewing = nil
        syncKeys()
        focus = true
    }
    func actions(_ hit:Hit) {
        selected = hit.id
        commandsFor = hit
        commandIndex = 0
        focus = false
        syncKeys()
        pulse()
    }
    func perform(_ action:ResultAction,_ hit:Hit) {
        pulse()
        switch action {
        case .open: m.close(); hit.run()
        case .reveal:
            guard let url = hit.url else { return }
            m.close()
            workspace.activateFileViewerSelecting([url])
        case .pin,.unpin:
            if let app = hit.app { m.pin(app) }
            back()
        case .copy,.title:
            let text = action == .copy ? hit.url?.path : hit.title
            guard let text else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text,forType:.string)
            m.close()
        case .quick:
            guard hit.canPreview else { return }
            commandsFor = nil
            previewing = hit
            focus = false
            syncKeys()
        }
    }
    func key(_ e:NSEvent) {
        if e.keyCode == 53 { back(); return }
        if e.keyCode == 40 {
            if commandsFor != nil { back() } else if let hit = previewing ?? current { previewing = nil; actions(hit) }
            return
        }
        if e.keyCode == 49 || e.keyCode == 16 {
            if previewing != nil { back() }
            else if let hit = commandsFor ?? current { perform(.quick,hit) }
            return
        }
        if let hit = commandsFor {
            let list = hit.commands(m.pins)
            if [125,126].contains(e.keyCode) {
                commandIndex = (commandIndex + (e.keyCode == 125 ? 1 : list.count-1)) % list.count
                pulse(.alignment)
            } else if list.indices.contains(commandIndex) { perform(list[commandIndex],hit) }
        } else if let hit = previewing ?? current {
            if [125,126].contains(e.keyCode) { return }
            perform(e.modifierFlags.contains(.command) && hit.url != nil ? .reveal : .open,hit)
        }
    }
    @ViewBuilder var header:some View {
        HStack(spacing:12) {
            if let hit = commandsFor ?? previewing {
                Button { back() } label: { Image(systemName:"chevron.left") }.help("Back  Esc")
                Text(hit.title).font(.headline).lineLimit(1)
                Spacer()
                Text(commandsFor != nil ? "Actions" : "Quick Look").foregroundStyle(.secondary)
            } else {
                Image(systemName:"magnifyingglass").font(standalone ? .title2 : .body).foregroundStyle(accent)
                TextField(m.page == .windows ? "Filter apps and windows" : "Search apps, files, > actions or @ windows",text:$query)
                    .focused($focus).textFieldStyle(.plain).font(standalone ? .system(size:21,weight:.medium) : .title3)
                    .onSubmit { if let hit = current { perform(.open,hit) } }
                if !query.isEmpty { Button { query = ""; focus = true } label: { Image(systemName:"xmark.circle.fill") } }
                else if standalone { Image(systemName:"water.waves").foregroundStyle(.secondary) }
            }
        }.buttonStyle(.plain).padding(.horizontal,12).frame(height:standalone ? 49 : 42)
            .background(.primary.opacity(standalone ? 0 : 0.07),in:RoundedRectangle(cornerRadius:13))
    }
    func hitRow(_ row:Hit)->some View {
        HStack(spacing:8) {
            Button { perform(.open,row) } label: {
                HStack(spacing:11) {
                    if let app = row.app { AppIcon(app:app) }
                    else { Image(systemName:row.symbol).font(.title3).frame(width:36,height:36).background(.primary.opacity(0.07),in:RoundedRectangle(cornerRadius:10)) }
                    VStack(alignment:.leading,spacing:2) {
                        Text(row.title).fontWeight(.medium)
                        Text(row.detail).font(.caption).foregroundStyle(.secondary)
                    }.lineLimit(1)
                    Spacer()
                    if let app = row.app,m.pins.contains(app.id) { Image(systemName:"pin.fill").foregroundStyle(accent).font(.caption) }
                }.contentShape(Rectangle())
            }
            if row.canPreview {
                Button { selected = row.id; perform(.quick,row) } label: { Image(systemName:"eye").frame(width:26,height:30) }.help("Quick Look  ⌘Y")
            }
            Button { actions(row) } label: { Image(systemName:"ellipsis").frame(width:28,height:30).contentShape(Rectangle()) }.accessibilityLabel("Actions for "+row.title).help("Actions  ⌘K")
        }.buttonStyle(.plain).padding(.horizontal,9)
    }
    @ViewBuilder var content:some View {
        if let hit = previewing,let url = hit.url {
            FilePreview(url:url).clipShape(RoundedRectangle(cornerRadius:12)).frame(maxWidth:.infinity,maxHeight:.infinity)
        } else if let hit = commandsFor {
            let list = hit.commands(m.pins)
            VStack(spacing:4) {
                ForEach(Array(list.enumerated()),id:\.element.id) { i,action in
                    Button { perform(action,hit) } label: {
                        HStack(spacing:12) {
                            Image(systemName:action.symbol).frame(width:22)
                            Text(action == .open ? hit.verb : action.rawValue)
                            Spacer()
                            if i == commandIndex { Image(systemName:"return") }
                        }.padding(12).background(accent.opacity(commandIndex == i ? 0.18 : 0),in:RoundedRectangle(cornerRadius:12)).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
            }
        } else {
            GeometryReader { space in
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:3) {
                            if rows.isEmpty { Text("No matches").foregroundStyle(.secondary).padding() }
                            ForEach(rows) { row in
                                hitRow(row).frame(height:floor((space.size.height-15)/6))
                                    .background(accent.opacity(selected == row.id ? 0.19 : 0),in:RoundedRectangle(cornerRadius:11)).id(row.id)
                            }
                        }
                    }.onChange(of:selected) { if let selected { proxy.scrollTo(selected) } }
                    .onAppear { if let selected { proxy.scrollTo(selected) } }
                }
            }
        }
    }
    @ViewBuilder var footer:some View {
        if commandsFor != nil { Text("↑ ↓   Choose an action       ↩   Select       esc   Back") }
        else if previewing != nil { Text("Space   Back       ↩   Open       ⌘K   Actions") }
        else if m.page == .windows && !m.trusted {
            Button("Enable individual windows in Accessibility…") {
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
                workspace.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }.buttonStyle(.link)
        } else {
            HStack(spacing:12) {
                if let hit = current {
                    Text("↩  "+hit.verb)
                    if hit.canPreview { Text(navigated ? "Space  Preview" : "⌘Y  Preview") }
                    if hit.url != nil { Text("⌘↩  Finder") }
                }
                Spacer()
                if let hit = current { Button("Actions  ⌘K") { actions(hit) }.buttonStyle(.plain) }
                else { Text("Try   timer 15    ·    task Buy milk    ·    web Tokyo") }
            }.lineLimit(1).padding(.horizontal,7)
        }
    }
    var body:some View {
        VStack(spacing:9) {
            header
            if standalone { Divider() }
            content
            if standalone { Divider() }
            footer.font(.caption).foregroundStyle(.primary.opacity(0.8)).frame(height:20)
        }.onAppear { refresh(reset:true); focus = true }
        .onDisappear { files.stop() }
        .onChange(of:query) { old,new in
            if new.hasPrefix("@") && !old.hasPrefix("@") { m.switchList() }
            if m.page == .search && !m.shielded { files.find(query) }; refresh(reset:true) }
        .onChange(of:files.urls) { refresh() }
        .onChange(of:m.catalog.map(\.id)) { refresh() }
        .onReceive(m.$windows.dropFirst().receive(on:DispatchQueue.main)) { _ in if m.page == .windows || query.hasPrefix("@") { refresh() } }
        .onChange(of:m.running.map(\.id)) { if m.page == .windows || query.hasPrefix("@") { m.switchList() } else { refresh() } }
        .onChange(of:m.pins) { refresh() }
        .onChange(of:m.missingPins) { refresh() }
        .onChange(of:m.remaining == 0) { if query.hasPrefix(">") { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for:.resultKey)) { note in
            if let e = note.object as? NSEvent { key(e) }
        }
        .onReceive(NotificationCenter.default.publisher(for:.driftArrow)) { note in
            guard let event = note.object as? NSEvent, !rows.isEmpty else { return }
            let i = min(max(0,rows.count-1),max(0,index + (event.keyCode == 125 ? 1 : -1)))
            if i != index { pulse(.alignment) }
            selected = rows[i].id
            navigated = true
            syncKeys()
        }
    }
}
struct Dashboard: View {
    var mint:Color { m.skin.accent.color }
    @ObservedObject var m: Model
    var body: some View {
        VStack(spacing:16) {
            HStack {
                Image(systemName:"water.waves").foregroundStyle(mint).font(.title2)
                Text("Drift").bold().fixedSize()
                Spacer()
                ForEach(Page.allCases,id:\.self) { p in
                    Button { if m.page != p { m.show(p) } } label: {
                        Text(p.rawValue).fixedSize().padding(.horizontal,9).padding(.vertical,6).background(.primary.opacity(m.page == p ? 0.14 : 0),in:Capsule())
                    }
                }
                Spacer()
                Button { pulse(.generic); (NSApp.delegate as? Controller)?.openSettings() } label: { Image(systemName:"gearshape") }.help("Settings  ⌘,")
                Button { pulse(.generic); m.close() } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary) }
            }.buttonStyle(.plain)
            Group {
                if m.page == .home { Home(m:m) }
                else if m.page == .clips && m.shielded { Spacer(); Label("Clipboard paused",systemImage:"eye.slash"); Spacer() }
                else if m.page == .clips { Clips(shelf:m.shelf,close:m.close) }
                else { Results(m:m) }
            }.id(m.page).transition(.opacity.combined(with:.scale(scale:motion ? 0.94 : 1,anchor:.top)))
        }.padding(20).frame(width:490,height:440).glass(28).padding(12).driftSurface(m.skin)
    }
}

extension Notification.Name { static let driftArrow = Notification.Name("DriftArrow") }
