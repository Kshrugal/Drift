import SwiftUI

extension Model {
    func actionHits(_ term:String) -> [Hit] {
        guard let c = NSApp.delegate as? Controller else { return [] }
        let query = String(term.dropFirst()).trimmingCharacters(in:.whitespaces)
        var hits = [Hit]()
        func add(_ name:String,_ detail:String,_ icon:String,_ run:@escaping ()->Void) {
            guard matchRank(name,query) != nil else { return }
            hits.append(Hit(id:"action/"+name,title:name,detail:detail,symbol:icon,run:run))
        }
        add("Drift settings","Appearance, shortcuts and privacy","gearshape") { c.openSettings() }
        add("Move bar to "+(c.top ? "bottom" : "top"),"Changes the active screen edge","arrow.up.arrow.down") { c.move() }
        add(c.shields.contains("presentation") ? "End presentation" : "Presentation mode","Toggle private content and pause capture","eye.slash") { c.presentation() }
        if remaining > 0 {
            add(paused ? "Resume timer" : "Pause timer",clock,"timer") { self.pauseTimer() }
            add("Extend timer","Add five minutes","plus.circle") { self.extendTimer() }
            add("End timer","Stop this session","stop.circle") { self.start(0) }
        } else { add("Focus timer","Start 25 minutes","timer") { self.start(25) } }
        if shelf.enabled && !shielded {
            add(shelf.paused ? "Resume clips" : "Pause clips","Clipboard history · 15 minutes","clipboard") { self.shelf.pause(!self.shelf.paused) }
        }
        if let n = c.notch {
            add("Audio output","Choose a sound device","airplayaudio") { n.show(); n.presentOutputs() }
            add("Show island","Expand the player","waveform") { n.show(); n.dismissLater(5) }
            if self.player.track.active { add("Play or pause","Control the current player","playpause") { self.player.send(2) } }
        }
        if Dock.active {
            add("Restore Dock","Restore Apple Dock preferences and restart the Dock","dock.rectangle") { c.dockMode() }
        }
        return hits
    }
    func overflow() -> [Hit] {
        let onscreen = Set(apps.prefix(limit).map(\.id))
        return pins.filter { !onscreen.contains($0) }.map { path in
            let app = Entry(url:URL(fileURLWithPath:path))
            let missing = missingPins.contains(path)
            return Hit(id:"extra:"+path,title:app.name,detail:missing ? "Unavailable · Locate or remove" : "Pinned",symbol:"app",app:app,url:app.url) {
                if missing { self.repair(app) } else { app.open() }
            }
        }
    }
    func repair(_ app:Entry) {
        let alert = NSAlert()
        alert.messageText = "Locate "+app.name+"?"
        alert.informativeText = "This pinned app is missing or its volume is disconnected."
        for title in ["Locate…","Cancel","Remove pin"] { alert.addButton(withTitle:title) }
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.applicationBundle]
            guard panel.runModal() == .OK, let url = panel.url, !pins.contains(url.path),
                  let index = pins.firstIndex(of:app.id) else { return }
            pins[index] = url.path
        case .alertThirdButtonReturn: pins.removeAll { $0 == app.id }
        default: break
        }
    }
}

struct StagedFiles:View {
    @ObservedObject var layout:Layout
    var body:some View {
        VStack(spacing:8) {
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {
                    ForEach(layout.staged,id:\.self) { url in
                        VStack(spacing:5) {
                            Image(systemName:url.hasDirectoryPath ? "folder.fill" : "doc.fill").font(.title2).foregroundStyle(layout.skin.accent.color)
                            Text(url.lastPathComponent).font(.caption).lineLimit(1).truncationMode(.middle)
                        }.frame(width:96,height:60).background(.white.opacity(0.08),in:RoundedRectangle(cornerRadius:13))
                            .draggable(url).help("Drag to another app")
                            .contextMenu {
                                Button("Reveal in Finder") { workspace.activateFileViewerSelecting([url]) }
                                Button("Remove from shelf") { layout.staged.removeAll { $0 == url } }
                            }
                    }
                }
            }.frame(height:62)
            HStack {
                Text(String(layout.staged.count)+" staged · Originals stay in place").foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { layout.staged = [] }
                Button("Player") { layout.showFiles = false }
            }.font(.caption).buttonStyle(.plain)
        }
    }
}

struct FolderStack:View {
    @State private var items:[URL] = []
    @State private var message = "Loading…"
    @AppStorage("stackFolder",store:prefs) private var path = ""
    var body:some View {
        let folder = path.isEmpty ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads") : URL(fileURLWithPath:path)
        Group {
            Button("Open "+folder.lastPathComponent) { workspace.open(folder) }
            Divider()
            if items.isEmpty { Text(message) }
            ForEach(items,id:\.self) { item in Button(item.lastPathComponent) { workspace.open(item) } }
            Divider()
            Button("Choose folder…") {
                let dialog = NSOpenPanel()
                dialog.canChooseFiles = false
                dialog.canChooseDirectories = true
                if dialog.runModal() == .OK, let url = dialog.url { path = url.path }
            }
            if !path.isEmpty { Button("Use Downloads") { path = "" } }
        }.task(id:folder) {
            let result = await Task.detached(priority:.utility) { () -> [URL]? in
                guard let listing = FileManager.default.enumerator(at:folder,includingPropertiesForKeys:[.contentModificationDateKey],options:[.skipsHiddenFiles,.skipsSubdirectoryDescendants]) else { return nil }
                let items = listing.prefix(200).compactMap { $0 as? URL }.map { ($0,(try? $0.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
                return items.sorted { $0.1 > $1.1 }.prefix(10).map { $0.0 }
            }.value
            guard !Task.isCancelled else { return }
            message = result == nil ? "Folder unavailable" : "Empty folder"
            items = result ?? []
        }
    }
}
