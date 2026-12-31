import SwiftUI
enum Hint { case system, calendar, music, clips, search }
struct MonthView: View {
    @Environment(\.skin) var skin
    let cal = Calendar.current
    let date = Date()
    var body:some View {
        let start = cal.dateInterval(of:.month,for:date)!.start
        let offset = (cal.component(.weekday,from:start)-cal.firstWeekday+7)%7
        let count = cal.range(of:.day,in:.month,for:date)!.count
        VStack(alignment:.leading,spacing:10) {
            Text(date,format:.dateTime.month(.wide).year()).font(.headline)
            VStack(spacing:4) {
                HStack(spacing:6) {
                    ForEach(0..<7,id:\.self) { i in
                        Text(cal.veryShortWeekdaySymbols[(i+cal.firstWeekday-1)%7]).font(.caption.bold()).foregroundStyle(.primary.opacity(0.75)).frame(width:26)
                    }
                }
                ForEach(0..<((offset+count+6)/7),id:\.self) { week in
                    HStack(spacing:6) {
                        ForEach(0..<7,id:\.self) { column in
                            let day = week*7+column-offset+1
                            let today = day == cal.component(.day,from:date)
                            Text(day < 1 || day > count ? "" : String(day)).frame(width:26,height:26).foregroundStyle(today ? ((skin?.accent.g ?? 1) > 0.6 ? Color.black : Color.white) : .primary).background(today ? (skin?.accent.color ?? mint) : Color.clear,in:Circle())
                        }
                    }
                }
            }
        }.padding(16).frame(width:250).glass(20)
    }
}
struct Tip:View {
    @Environment(\.skin) var skin
    let icon:String
    let title:String
    let subtitle:String
    var body:some View {
        HStack(spacing:12) {
            Image(systemName:icon).font(.title2).foregroundStyle(skin?.accent.color ?? mint)
            VStack(alignment:.leading,spacing:4) {
                Text(title).bold()
                Text(subtitle).foregroundStyle(.primary.opacity(0.75)).font(.caption)
            }
        }.padding(14).glass(18)
    }
}
extension Controller {
    func pop<V:View>(_ view:V,at x:CGFloat) {
        let host = NSHostingView(rootView:view.padding(10).driftSurface(m.skin))
        let size = host.fittingSize
        preview.contentView = host
        preview.setFrame(aligned(size:size,padding:10,x:x,withinDock:false),display:true)
        hoverTick()
        preview.alphaValue = motion ? 0 : 1
        preview.orderFrontRegardless()
        updateEdgeTimer()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = motion ? 0.1 : 0
            preview.animator().alphaValue = 1
        }
    }
    func hint(_ kind:Hint?,x:CGFloat) {
        hoveringTile = kind != nil
        hoverWork?.cancel()
        guard let kind else { checkPointer(); return }
        endPreview()
        guard !m.editing, !prefs.bool(forKey:"noHints"), !panel.isVisible, !folded else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.folded, self.bar.isVisible, !self.panel.isVisible else { return }
            switch kind {
            case .system:
                self.showingHardware = true
                self.m.sample(true)
                self.pop(HardwareCard(m:self.m),at:x)
            case .calendar: self.pop(MonthView(),at:x)
            case .music:
                if self.m.compactHome {
                    self.pop(Tip(icon:"house",title:"Home  ⌃⌥H",subtitle:self.m.remaining > 0 ? self.m.clock+" remaining" : "Focus timer and tasks"),at:x)
                } else { self.pop(Player(player:self.m.player).frame(width:330).glass(18),at:x) }
            case .clips: self.pop(Tip(icon:"clipboard",title:"Clipboard  ⌃⌥V",subtitle:self.m.shelf.enabled ? "\(self.m.shelf.clips.count) of 25 items saved" : "History is off"),at:x)
            case .search: self.pop(Tip(icon:"magnifyingglass",title:"Search  "+self.searchShortcut,subtitle:"Drop an app here to pin it"),at:x)
            }
        }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline:.now()+hintDelay,execute:work)
    }
    var hintDelay:Double { prefs.object(forKey:"hintDelay") as? Double ?? 0.22 }
}
