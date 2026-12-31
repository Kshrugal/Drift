import SwiftUI

struct Calculation {
    var input:ArraySlice<Character>
    init(_ text:String) { input = ArraySlice(text.replacingOccurrences(of:"×",with:"*").replacingOccurrences(of:"÷",with:"/").replacingOccurrences(of:"−",with:"-")) }
    mutating func take(_ char:Character)->Bool {
        while input.first == " " { input.removeFirst() }
        if input.first == char { input.removeFirst(); return true }
        return false
    }
    mutating func atom()->Double? {
        if take("-") { return atom().map { -$0 } }
        if take("(") { guard let x = sum(), take(")") else { return nil }; return x }
        let digits = input.prefix { $0.isNumber || $0 == "." }
        guard let n = Double(String(digits)) else { return nil }
        input.removeFirst(digits.count)
        return take("%") ? n/100 : n
    }
    mutating func product()->Double? {
        guard var x = atom() else { return nil }
        while true {
            if take("*") { guard let y = atom() else { return nil }; x *= y }
            else if take("/") { guard let y = atom(), y != 0 else { return nil }; x /= y }
            else { return x }
        }
    }
    mutating func sum()->Double? {
        guard var x = product() else { return nil }
        while true {
            if take("+") { guard let y = product() else { return nil }; x += y }
            else if take("-") { guard let y = product() else { return nil }; x -= y }
            else { return x }
        }
    }
    static func answer(_ q:String)->String? {
        guard q.count <= 150,q.contains(where:{"+-*/×÷%−".contains($0)}) else { return nil }
        var parser = Calculation(q)
        guard let x = parser.sum(), x.isFinite,parser.input.isEmpty else { return nil }
        return String(format:"%.12g",x)
    }
}

struct Hit:Identifiable {
    let id:String
    let title:String
    let detail:String
    let symbol:String
    var app:Entry?
    var url:URL?
    var run:()->Void
}
func matchRank(_ title:String,_ term:String)->Int? { rankNormalized(title.lowercased(),term) }
func rankNormalized(_ text:String,_ term:String)->Int? {
    if term.isEmpty { return 6 }
    if text == term { return 0 }
    if text.hasPrefix(term) { return 1 }
    if text.split(separator:" ").compactMap(\.first).map(String.init).joined().hasPrefix(term) { return 2 }
    if text.contains(" "+term) { return 3 }
    if text.contains(term) { return 4 }
    guard term.count >= 3 else { return nil }
    var rest = text[...]
    for ch in term {
        guard let i = rest.firstIndex(of:ch) else { return nil }
        rest = rest[rest.index(after:i)...]
    }
    return 5
}
extension Model {
    func hits(_ raw:String,files:[URL]) -> [Hit] {
        let q = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        let term = q.lowercased()
        #if DEBUG
        if term == "driftpreviewfixture" {
            let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(".build/fixture.txt")
            return [Hit(id:url.path,title:"Drift preview test",detail:"Test document",symbol:"doc",url:url,run:{})]
        }
        #endif
        if page == .search && term.hasPrefix(">") { return actionHits(term) }
        if page == .windows || term.hasPrefix("@") {
            let q = term.hasPrefix("@") ? String(q.dropFirst()).trimmingCharacters(in:.whitespaces) : q
            let term = q.lowercased()
            let extra = page == .windows && term.isEmpty ? overflow() : []
            let hidden = Set(apps.dropFirst(limit).map(\.id))
            let ordered = page == .windows && term.isEmpty ? windows.filter { hidden.contains($0.app.id) && !pins.contains($0.app.id) } + windows.filter { !hidden.contains($0.app.id) || pins.contains($0.app.id) } : windows
            return extra + ordered.filter { term.isEmpty || matchRank($0.app.name,term) != nil || $0.detail.localizedCaseInsensitiveContains(q) }.map { row in
                Hit(id:row.id,title:row.app.name,detail:row.detail,symbol:"",app:row.app,url:row.app.url,run:row.select)
            }
        }
        var result = [Hit]()
        func add(_ title:String,_ detail:String,_ symbol:String,_ action:@escaping ()->Void) {
            result.append(Hit(id:symbol+"-"+title,title:title,detail:detail,symbol:symbol,run:action))
        }
        if let answer = Calculation.answer(q) {
            add(answer,"Calculation · Return to copy","equal") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(answer,forType:.string)
            }
        }
        if term.hasPrefix("timer "), let minutes = Int(term.dropFirst(6)),(1...720).contains(minutes) {
            add("Start a \(minutes)-minute timer","Focus timer","timer") { self.start(minutes) }
        }
        if term.hasPrefix("task "),q.count > 5 {
            let title = String(q.dropFirst(5))
            add(title,"Add to Drift tasks","checklist") { self.tasks.insert(TaskItem(title:title),at:0) }
        }
        if term.hasPrefix("https://") || term.hasPrefix("http://"),let url = URL(string:q),url.host != nil {
            add(q,"Open in browser","link") { workspace.open(url) }
        }
        let recent = shielded || prefs.bool(forKey:"noRecent") ? [] : prefs.stringArray(forKey:"recentApps") ?? []
        let runningIDs = Set(running.map(\.id))
        var ranked = [(Int,Entry)]()
        var seen = Set<String>()
        for app in apps+catalog where seen.insert(app.id).inserted {
            guard let rank = rankNormalized(app.normalized,term) else { continue }
            let weight = recent.firstIndex(of:app.id) ?? (pins.contains(app.id) ? 10 : runningIDs.contains(app.id) ? 11 : 12)
            ranked.append((rank*20+weight,app))
        }
        ranked.sort { $0.0 == $1.0 ? $0.1.name.localizedStandardCompare($1.1.name) == .orderedAscending : $0.0 < $1.0 }
        let hits = ranked.map { _,app in
            Hit(id:app.id,title:app.name,detail:runningIDs.contains(app.id) ? "Running" : pins.contains(app.id) ? "Pinned" : "Application",symbol:"",app:app,url:app.url) {
                if !self.shielded && !prefs.bool(forKey:"noRecent") { prefs.set(Array(([app.id]+recent.filter{$0 != app.id}).prefix(8)),forKey:"recentApps") }
                app.open()
            }
        }
        let count = term.isEmpty ? 5 : 4
        result += hits.prefix(count)
        let destinations = [("Downloads","arrow.down.circle",NSHomeDirectory()+"/Downloads"),("Documents","folder",NSHomeDirectory()+"/Documents"),("Desktop","desktopcomputer",NSHomeDirectory()+"/Desktop"),("AirDrop","airplayaudio","/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app")]
        for (name,symbol,path) in destinations where matchRank(name,term) != nil {
            let url = URL(fileURLWithPath:path)
            result.append(Hit(id:"shortcut:"+path,title:name,detail:"Finder",symbol:symbol,url:url) { workspace.open(url) })
        }
        if matchRank("Drift Settings",term) != nil {
            add("Drift Settings","Appearance and behavior","gearshape") { (NSApp.delegate as? Controller)?.openSettings() }
        }
        if !term.isEmpty {
            for (name,key) in [("Wi-Fi","wifi-settings-extension"),("Bluetooth","BluetoothSettings"),("Sound","Sound-Settings.extension"),("Displays","Displays-Settings.extension"),("Keyboard","Keyboard-Settings.extension")] where matchRank(name,term) != nil {
                add(name,"System Settings","slider.horizontal.3") {
                    if let u = URL(string:"x-apple.systempreferences:com.apple."+key) { workspace.open(u) }
                }
            }
            for url in files where !seen.contains(url.path) && !result.contains(where:{ $0.url == url }) {
                result.append(Hit(id:url.path,title:url.lastPathComponent,detail:url.deletingLastPathComponent().lastPathComponent,symbol:"doc",url:url) { workspace.open(url) })
            }
            if term.hasPrefix("web ") {
                let q = String(q.dropFirst(4))
                var components = URLComponents(string:"https://www.google.com/search")!
                components.queryItems = [URLQueryItem(name:"q",value:q)]
                if let url = components.url { result.removeAll(); add("Search Google for “"+q+"”","Opens in your browser","globe") { workspace.open(url) } }
            }
        }
        result += hits.dropFirst(count)
        return result
    }
}

final class FileLookup:ObservableObject {
    static let folders = ["Desktop","Documents","Downloads"]
    @Published var urls:[URL] = []
    private var search:NSMetadataQuery?
    private var pending:DispatchWorkItem?
    func stop() {
        pending?.cancel()
        NotificationCenter.default.removeObserver(self)
        search?.stop()
        search = nil
    }
    func find(_ raw:String) {
        stop()
        urls = []
        let q = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.hasPrefix(">"), !q.hasPrefix("@"), q.count >= 2,q.count <= 100,!prefs.bool(forKey:"noFiles"),!q.lowercased().hasPrefix("task "),!q.lowercased().hasPrefix("timer "),!q.lowercased().hasPrefix("web "),Calculation.answer(q) == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let query = NSMetadataQuery()
            let excluded = prefs.stringArray(forKey:"excludedScopes") ?? []
            let folders = Self.folders.filter { !excluded.contains($0) }
            guard !folders.isEmpty else { return }
            query.searchScopes = folders.map { NSHomeDirectory()+"/"+$0 }
            query.predicate = NSPredicate(format:"%K CONTAINS[cd] %@",NSMetadataItemFSNameKey,q)
            query.sortDescriptors = [NSSortDescriptor(key:NSMetadataItemFSContentChangeDateKey,ascending:false)]
            self.search = query
            NotificationCenter.default.addObserver(self,selector:#selector(self.finished(_:)),name:.NSMetadataQueryDidFinishGathering,object:query)
            query.start()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18,execute:work)
    }
    @objc func finished(_ note:Notification) {
        guard let query = search, note.object as? NSMetadataQuery === query else { return }
        query.disableUpdates()
        var list:[URL] = []
        for i in 0..<min(40,query.resultCount) {
            guard let item = query.result(at:i) as? NSMetadataItem, let path = item.value(forAttribute:NSMetadataItemPathKey) as? String else { continue }
            let url = URL(fileURLWithPath:path)
            guard
                  !url.lastPathComponent.hasPrefix("."),url.pathExtension != "app",!list.contains(url) else { continue }
            list.append(url)
            if list.count == 6 { break }
        }
        stop()
        urls = list
    }
    deinit { stop() }
}
