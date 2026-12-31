import SwiftUI

final class Layout: ObservableObject {
    @Published var staged:[URL] = [] {
        didSet { if staged.isEmpty { showFiles = false } }
    }
    @Published var showFiles = false
    @Published var dropActive = false
    @Published var duration = 0
    @Published var paused = false
    @Published var timerOpen = false
    @Published var finished = false
    var pauseTimer:()->Void = {}
    var extendTimer:()->Void = {}
    var endTimer:()->Void = {}
    private var expiry:DispatchWorkItem?
    func stage(_ urls:[URL]) -> Bool {
        let files = urls.filter { $0.isFileURL }
        guard !files.isEmpty else { return false }
        staged = Array((files+staged.filter { !files.contains($0) }).reduce(into:[URL]()) { list,url in
            if list.count < 12 && !list.contains(url) { list.append(url) }
        })
        expiry?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.staged = [] }
        expiry = task
        DispatchQueue.main.asyncAfter(deadline:.now()+900,execute:task)
        showFiles = true
        expand()
        return true
    }
    var seeking = false
    @Published var peek = false
    @Published var lines = false
    @Published var notice: Notice?
    @Published var open = false
    @Published var pinned = false
    @Published var notch: CGFloat = 180
    @Published var top: CGFloat = 34
    @Published var hardware = true
    @Published var skin = Skin.read()
    @Published var remaining = 0
    @Published var quiet = prefs.bool(forKey:"calm")
    @Published var cardSize = prefs.double(forKey:"islandScale")
    var scale: CGFloat { cardSize > 0 ? min(1.16,max(0.86,cardSize)) : min(1.14,max(0.9,skin.size)) }
    var width: CGFloat { max(ceil(466 * scale),notch + 244) }
    var height: CGFloat { top + 2 + ceil(116 * scale) }
    var capWidth:CGFloat { notch + 104 }
    var openPage:(Page)->Void = {_ in}
    var timer:()->Void = {}
    var settings:()->Void = {}
    var togglePin: () -> Void = {}
    var outputs: () -> Void = {}
    var expand: () -> Void = {}
}

struct Outline: Shape {
    var width: CGFloat
    var height: CGFloat
    var animatableData: AnimatablePair<CGFloat,CGFloat> {
        get { .init(width,height) }
        set { width = newValue.first; height = newValue.second }
    }
    func path(in rect: CGRect) -> Path {
        let w = width, h = height, r = min(30,h * 0.39)
        var p = Path()
        p.move(to: .zero)
        p.addQuadCurve(to: CGPoint(x: 9,y: 9),control: CGPoint(x: 9,y: 0))
        p.addLine(to: CGPoint(x: 9,y: h-r))
        p.addQuadCurve(to: CGPoint(x: 9+r,y: h),control: CGPoint(x: 9,y: h))
        p.addLine(to: CGPoint(x: w-9-r,y: h))
        p.addQuadCurve(to: CGPoint(x: w-9,y: h-r),control: CGPoint(x: w-9,y: h))
        p.addLine(to: CGPoint(x: w-9,y: 9))
        p.addQuadCurve(to: CGPoint(x: w,y: 0),control: CGPoint(x: w-9,y: 0))
        p.closeSubpath()
        return p.offsetBy(dx: (rect.width-w)/2,dy: 0)
    }
}

struct Meter: NSViewRepresentable {
    let playing: Bool
    let color: Color
    func makeNSView(context: Context) -> Bars { Bars() }
    func updateNSView(_ view: Bars,context: Context) {
        view.apply(playing:playing,reduce:context.environment.accessibilityReduceMotion,tint:NSColor(color).cgColor)
    }
    // The compositor runs the loop without waking SwiftUI for each frame.
    final class Bars: NSView {
        private let bars = (0..<5).map { _ in CALayer() }
        override init(frame: NSRect) {
            super.init(frame:frame)
            wantsLayer = true
            for (i,bar) in bars.enumerated() {
                bar.position = CGPoint(x:4+Double(i)*4.5,y:11)
                bar.cornerRadius = 1.25
                layer?.addSublayer(bar)
            }
        }
        required init?(coder:NSCoder) { fatalError() }
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        func apply(playing:Bool,reduce:Bool,tint:CGColor) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (i,bar) in bars.enumerated() {
                bar.backgroundColor = tint
                let height: CGFloat = playing ? [10,16,19,14,9][i] : 3
                bar.bounds = CGRect(x:0,y:0,width:2.5,height:height)
                if playing && !reduce {
                    if bar.animation(forKey:"pulse") != nil { continue }
                    let pulse = CABasicAnimation(keyPath:"bounds.size.height")
                    pulse.fromValue = 3.0
                    pulse.toValue = height
                    pulse.duration = [0.32,0.21,0.36,0.26,0.19][i]
                    pulse.timeOffset = Double(i)*0.105
                    pulse.timingFunction = CAMediaTimingFunction(name:.easeInEaseOut)
                    pulse.autoreverses = true
                    pulse.repeatCount = .infinity
                    bar.add(pulse,forKey:"pulse")
                } else { bar.removeAnimation(forKey:"pulse") }
            }
            CATransaction.commit()
        }
    }
}

struct SoftButton: ButtonStyle {
    @State private var over = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
            .background(Circle().fill(.primary.opacity(over ? 0.10 : 0)))
            .scaleEffect(configuration.isPressed && motion ? 0.89 : 1)
            .animation(snap,value:configuration.isPressed)
            .onHover { over = $0 }
    }
}

enum Touch {
    static var enabled: Bool {
        get { !prefs.bool(forKey: "silentTouch") }
        set { prefs.set(!newValue,forKey: "silentTouch") }
    }
    @MainActor static func tick(_ pattern: NSHapticFeedbackManager.FeedbackPattern = .alignment) {
        pulse(pattern)
    }
}

struct Scrubber: View {
    let track: Track
    let accent:Color
    let visible: Bool
    let seek: (Double) -> Void
    let onSeeking:(Bool)->Void
    @State private var drag: Double?
    @State private var over = false
    @AppStorage("totalTime",store:prefs) var total = false
    func clock(_ s: Double) -> String {
        let n = Int(max(0,s))
        return n >= 3600 ? String(format: "%d:%02d:%02d",n/3600,n/60%60,n%60) :
            String(format: "%d:%02d",n/60,n%60)
    }
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25,paused: !visible || !track.playing || drag != nil)) { tick in
            let value = drag ?? track.position(tick.date)
            let wide = track.duration >= 3600
            HStack(spacing: 9) {
                Text(clock(value)).frame(width: wide ? 52 : 32,alignment: .leading)
                GeometryReader { geo in
                    let width = max(1,geo.size.width)
                    let amount = min(width,width * value / max(0.001,track.duration))
                    Capsule().fill(.primary.opacity(0.19))
                    .frame(height: over || drag != nil ? 6 : 4)
                    .overlay(alignment: .leading) {
                        Capsule().fill(accent).frame(width: amount,height: over || drag != nil ? 6 : 4)
                        Circle().fill(.white).frame(width: 10,height: 10)
                            .offset(x: amount-5).opacity(over || drag != nil ? 1 : 0)
                    }
                    .frame(height: geo.size.height).contentShape(Rectangle())
                    .onHover { over = $0 }
                    .animation(.easeOut(duration: 0.15),value: over)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { event in
                            if drag == nil { onSeeking(true) }
                            let next = track.duration * min(1,max(0,event.location.x / width))
                            if let last = drag, last != next, next == 0 || next == track.duration { Touch.tick() }
                            drag = next
                        }
                        .onEnded { _ in
                            if let drag { seek(drag); Touch.tick() }
                            drag = nil
                            onSeeking(false)
                        })
                }.frame(height: 24)
                .onDisappear { onSeeking(false) }
                .accessibilityElement(children: .ignore).accessibilityLabel("Playback position")
                .accessibilityValue(clock(value))
                .accessibilityAdjustableAction { seek(max(0,min(track.duration,value + ($0 == .increment ? 10 : -10)))) }
                Button {
                    total.toggle()
                    Touch.tick()
                } label: {
                    Text(total ? clock(track.duration) : "−" + clock(track.duration-value))
                        .frame(width: wide ? 58 : 37,height: 24,alignment: .trailing).contentShape(Rectangle())
                }.buttonStyle(.plain).help(total ? "Show remaining time" : "Show duration")
            }.font(.system(size: 11,weight: .medium).monospacedDigit())
                .foregroundStyle(.primary.opacity(0.76))
        }
    }
}

struct NotchView:View {
    @ObservedObject var player:Playback
    @ObservedObject var layout:Layout
    @Environment(\.accessibilityReduceMotion) var reduced
    @StateObject private var lyrics = Lyrics()
    @AppStorage("lyricsAllowed",store:prefs) private var allowed = false
    @State private var copied = false
    @State private var copyReset:DispatchWorkItem?
    var t:Track { player.track }
    // Lift dark accents against the black camera surround without changing hue.
    var accent:Color {
        let c = layout.skin.accent
        let lift = max(0,0.52 - (0.25*c.r + 0.65*c.g + 0.1*c.b))
        return Color(red:c.r+(1-c.r)*lift,green:c.g+(1-c.g)*lift,blue:c.b+(1-c.b)*lift)
    }
    var ink:Color { .black }
    var animate:Bool { !reduced && !layout.quiet }
    var clock:String { String(format:"%02d:%02d",layout.remaining/60,layout.remaining%60) }
    var body:some View {
        let expanded = layout.open
        let shape = Outline(width:expanded ? layout.width+18 : layout.capWidth,
                            height:expanded ? layout.height : layout.top+2)
        VStack(spacing:0) {
            if expanded {
                header.frame(width:layout.width-32,height:layout.top+2)
                    .transition(.opacity)
                playerBody
                    .scaleEffect(layout.scale)
                    .frame(width:layout.width,height:ceil(116*layout.scale))
                    .transition(.opacity.combined(with:.offset(y:-14)))
            } else {
                cap.frame(height:layout.top+2).transition(.opacity)
            }
        }
        .frame(width:layout.width+30,height:layout.height+24,alignment:.top)
        .overlay(alignment:.top) { if t.active && !(expanded && (layout.showFiles || layout.timerOpen)) { mediaAnchors } }
        .background(Color.black)
        .clipShape(shape)
        .contentShape(shape)
        .overlay { if layout.dropActive { shape.stroke(accent,lineWidth:3) } }
        .dropDestination(for:URL.self) { urls,_ in
            !prefs.bool(forKey:"disableDrop") && layout.stage(urls)
        } isTargeted: { over in layout.dropActive = over && !prefs.bool(forKey:"disableDrop") }
        .environment(\.colorScheme,.dark)
        .animation(animate ? .spring(response:expanded ? 0.235 : 0.19,dampingFraction:0.86) : nil,value:expanded)
        .onChange(of:allowed) { if !allowed { lyrics.clear(); layout.lines = false } }
        .onChange(of:t.identity) { copied = false; copyReset?.cancel() }
    }
    // Keep one artwork view and one compositor-driven meter alive across both states.
    var mediaAnchors:some View {
        let h = layout.top+2
        let side = min(24,h-10)
        let open = layout.open
        let compactX = layout.notch/2+20
        let scale = layout.scale
        return ZStack(alignment:.top) {
            Button {
                if layout.open { activate() } else { layout.expand() }
            } label: {
                artwork(60)
                    .overlay {
                        if layout.remaining > 0 && layout.duration > 0 {
                            RoundedRectangle(cornerRadius:15,style:.continuous)
                                .trim(from:0,to:min(1,CGFloat(layout.remaining)/CGFloat(layout.duration)))
                                .stroke(accent,style:StrokeStyle(lineWidth:3,lineCap:.round)).padding(-3)
                        }
                    }.scaleEffect(open ? scale : side/60)
                    .frame(width:open ? 60*scale : 40,height:open ? 60*scale : h)
                    .contentShape(Rectangle())
            }.buttonStyle(Bounce())
                .accessibilityLabel(open ? (player.demo ? "Exit preview" : "Open player") : "Expand island")
                .offset(x:open ? -185*scale : -compactX,y:open ? h+11*scale : 0)
            Button(action:layout.outputs) {
                Meter(playing:t.playing && animate,color:accent)
                    .frame(width:26,height:22)
                    .frame(width:open ? 26 : 40,height:h).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Audio output").accessibilityLabel("Audio output")
                .offset(x:open ? layout.width/2-81 : compactX)
        }
    }
    var cap:some View {
        HStack(spacing:0) {
            if !t.active {
                Button(action:layout.expand) {
                    Image(systemName:"water.waves").font(.system(size:16,weight:.medium))
                        .foregroundStyle(accent).frame(width:40,height:layout.top+2).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Expand island")
            }
            Color.clear.frame(width:layout.notch,height:layout.top+2).contentShape(Rectangle()).onTapGesture { layout.expand() }
            if !t.active {
                Button { layout.openPage(.search) } label: {
                    Image(systemName:"magnifyingglass").font(.system(size:14,weight:.semibold))
                        .foregroundStyle(.white.opacity(0.85)).frame(width:40,height:layout.top+2).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Search")
            }
        }.frame(width:layout.capWidth,height:layout.top+2)
    }
    func artwork(_ side:CGFloat)->some View {
        ZStack {
            LinearGradient(colors:[accent.opacity(0.75),accent.opacity(0.18)],startPoint:.topLeading,endPoint:.bottomTrailing)
            if let image = t.cover ?? t.icon {
                Image(nsImage:image).resizable().scaledToFill().frame(width:side,height:side)
            } else { Image(systemName:"music.note").font(.system(size:side*0.44,weight:.semibold)) }
        }.frame(width:side,height:side)
            .clipShape(RoundedRectangle(cornerRadius:side*0.23,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:side*0.23,style:.continuous).strokeBorder(.white.opacity(0.14)))
    }
    var playerBody:some View {
        VStack(spacing:6) {
            if layout.showFiles && !layout.staged.isEmpty { StagedFiles(layout:layout) }
            else if layout.timerOpen {
                VStack(spacing:12) {
                    HStack {
                        Image(systemName:layout.finished ? "checkmark.circle.fill" : "timer").foregroundStyle(accent)
                        Text(layout.finished ? "Time’s up" : clock).monospacedDigit()
                        Spacer()
                        if !layout.finished {
                            Button(layout.paused ? "Resume" : "Pause",action:layout.pauseTimer)
                            Button("+5 min",action:layout.extendTimer).disabled(layout.duration > 715*60)
                        }
                        Button(layout.finished ? "Done" : "End",action:layout.endTimer)
                    }.font(.headline).buttonStyle(.bordered)
                    GeometryReader { geo in
                        Capsule().fill(.white.opacity(0.13)).overlay(alignment:.leading) {
                            Capsule().fill(accent).frame(width:geo.size.width*min(1,CGFloat(layout.remaining)/CGFloat(max(1,layout.duration))))
                        }
                    }.frame(height:4)
                    Button("Back to "+(t.active ? "player" : "shortcuts")) { layout.timerOpen = false }.buttonStyle(.plain).font(.caption)
                }
            }
            else {
                if t.active { playback } else { idle }
                footer.frame(height:28)
            }
        }.padding(.horizontal,18)
            .frame(width:466,height:116)
            .animation(animate ? .easeOut(duration:0.15) : nil,value:t.identity)
            .animation(animate ? .easeOut(duration:0.14) : nil,value:layout.lines)
            .animation(animate ? .easeOut(duration:0.14) : nil,value:layout.peek)
    }
    private var headerTitle:String {
        if player.demo { return "Exit preview" }
        if layout.timerOpen { return layout.paused ? "Paused" : "Focus" }
        if layout.finished { return "Time’s up" }
        if layout.remaining > 0 { return clock }
        return t.active ? (t.sourceName.isEmpty ? "Playing" : t.sourceName) : "Drift"
    }
    var header:some View {
        HStack(spacing:0) {
            Button {
                if player.demo { activate() }
                else if layout.remaining > 0 || layout.finished { layout.showFiles = false; layout.timerOpen.toggle(); pulse() }
                else { layout.openPage(.home) }
            } label: {
                HStack(spacing:7) {
                    Image(systemName:"water.waves").font(.system(size:16,weight:.medium)).foregroundStyle(accent)
                    Text(headerTitle)
                        .lineLimit(1).font(.system(size:12,weight:.semibold)).monospacedDigit()
                        .foregroundStyle(layout.remaining > 0 ? accent : .white.opacity(0.8))
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(layout.remaining > 0 ? "View timer" : "Home")
            Color.clear.frame(width:layout.notch+4)
            HStack(spacing:0) {
                if !layout.staged.isEmpty {
                    tool("tray","Staged files",layout.showFiles) { layout.showFiles.toggle() }
                    if t.active && !layout.showFiles && !layout.timerOpen { Color.clear.frame(width:26,height:26) }
                } else if t.active && !layout.timerOpen {
                    tool("quote.bubble","Synced lyrics",layout.lines) { pulse(); layout.lines.toggle() }
                    Color.clear.frame(width:26,height:26)
                } else {
                    tool("airplayaudio","Audio output",false,layout.outputs)
                }
                tool("pin",layout.pinned ? "Unpin" : "Keep open",layout.pinned,layout.togglePin)
                tool("gearshape","Drift settings",false,layout.settings)
            }.frame(maxWidth:.infinity,alignment:.trailing)
        }
    }
    func tool(_ icon:String,_ label:String,_ active:Bool,_ action:@escaping ()->Void)->some View {
        Button(action:action) {
            Image(systemName:active ? icon+".fill" : icon).font(.system(size:13,weight:.medium))
                .foregroundStyle(active ? accent : Color.primary.opacity(0.8))
                .frame(width:26,height:26).background(active ? accent.opacity(0.15) : .clear,in:Circle())
        }.buttonStyle(SoftButton()).help(label).accessibilityLabel(label)
    }
    var playback:some View {
        HStack(spacing:12) {
            Color.clear.frame(width:60,height:60)
            Group {
                if layout.lines && !layout.peek {
                    if allowed || player.demo { LiveLines(track:t,demo:player.demo,lyrics:lyrics) }
                    else {
                        VStack(alignment:.leading,spacing:4) {
                            Text("Share title and artist with LRCLIB for synced lyrics?").font(.caption).fixedSize(horizontal:false,vertical:true)
                            Button("Enable lyrics") { pulse(); allowed = true }.buttonStyle(.plain).foregroundStyle(accent).font(.caption.bold())
                        }
                    }
                } else {
                    Button(action:copyTrack) {
                        VStack(alignment:.leading,spacing:3) {
                            Text(t.title).font(.system(size:16,weight:.semibold))
                            if !t.artist.isEmpty { Text(t.artist).font(.system(size:13,weight:.medium)).foregroundStyle(.primary.opacity(0.76)) }
                            if copied || (!t.album.isEmpty && t.album != t.title) {
                                Text(copied ? "Copied" : t.album).font(.caption).foregroundStyle(copied ? accent : Color.secondary)
                            }
                        }.lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).help([t.title,t.artist,t.album,"Click to copy"].filter{!$0.isEmpty}.joined(separator:"\n"))
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            HStack(spacing:3) {
                control("backward.fill",5,"Previous")
                control(t.playing ? "pause.fill" : "play.fill",2,t.playing ? "Pause" : "Play")
                control("forward.fill",4,"Next")
            }.fixedSize()
        }.frame(height:62)
    }
    func control(_ icon:String,_ id:Int,_ label:String)->some View {
        let primary = id == 2
        return Button { pulse(); player.send(id) } label: {
            Image(systemName:icon).font(.system(size:primary ? 17 : 15,weight:.semibold))
                .foregroundStyle(primary ? ink : Color.primary)
                .frame(width:primary ? 40 : 32,height:primary ? 40 : 32)
                .background(primary ? accent : Color.clear,in:Circle())
        }.buttonStyle(SoftButton()).help(label).accessibilityLabel(label)
    }
    func copyTrack() {
        let text = [t.title,t.artist].filter{!$0.isEmpty}.joined(separator:" — ")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text,forType:.string)
        pulse()
        copied = true
        copyReset?.cancel()
        let task = DispatchWorkItem { copied = false }
        copyReset = task
        DispatchQueue.main.asyncAfter(deadline:.now()+1.1,execute:task)
    }
    func activate() {
        pulse()
        if player.demo { player.preview(false) }
        else if let app = t.source { app.activate() }
        else { workspace.open(URL(fileURLWithPath:"/System/Applications/Music.app")) }
    }
    var idle:some View {
        HStack(spacing:8) {
            shortcut("music.note","Music") { workspace.open(URL(fileURLWithPath:"/System/Applications/Music.app")) }
            shortcut("magnifyingglass","Search") { layout.openPage(.search) }
            shortcut("clipboard","Clips") { layout.openPage(.clips) }
            shortcut("timer",layout.remaining > 0 ? "View timer" : "25 min") { layout.timer() }
        }.frame(height:62)
    }
    func shortcut(_ icon:String,_ text:String,_ action:@escaping ()->Void)->some View {
        Button { pulse(); action() } label: {
            VStack(spacing:5) {
                Image(systemName:icon).font(.system(size:17,weight:.medium)).foregroundStyle(accent)
                Text(text).font(.system(size:11,weight:.medium))
            }.frame(maxWidth:.infinity).frame(height:60).background(.primary.opacity(0.065),in:RoundedRectangle(cornerRadius:14))
        }.buttonStyle(Bounce())
    }
    @ViewBuilder var footer:some View {
        if let notice = layout.notice {
            Readout(notice:notice,accent:accent)
        } else if t.active && t.duration > 0 {
            Scrubber(track:t,accent:accent,visible:layout.open && !layout.peek,seek:player.seek,onSeeking:{layout.seeking = $0}).id(t.identity)
        } else {
            HStack(spacing:6) {
                Image(systemName:t.active ? "waveform" : "music.note").foregroundStyle(accent)
                Text(player.offline ? "Reconnecting…" : t.active ? (t.playing ? "Playing live" : "Paused") : "Nothing playing").foregroundStyle(.primary.opacity(0.8))
                Spacer()
                if !t.active {
                    ForEach(["com.spotify.client","com.tidal.desktop"],id:\.self) { id in
                        if let url = workspace.urlForApplication(withBundleIdentifier:id) {
                            Button(url.deletingPathExtension().lastPathComponent) { pulse(); workspace.open(url) }.buttonStyle(.plain).foregroundStyle(accent)
                        }
                    }
                }
            }.font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct Readout: View {
    let notice: Notice
    let accent:Color
    var body: some View {
        HStack(spacing:9) {
            switch notice {
            case .volume(let value):
                Image(systemName: value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                if let value {
                    GeometryReader { geo in
                        Capsule().fill(.primary.opacity(0.2)).overlay(alignment:.leading) {
                            Capsule().fill(accent).frame(width:geo.size.width * CGFloat(value)/100)
                        }
                    }.frame(height:5).transaction { $0.animation = nil }
                    Text("\(value)%").monospacedDigit().frame(width:43)
                } else { Text("No software volume · Use device control") }
            case .output(let icon,let name,let battery):
                Image(systemName:icon).foregroundStyle(accent)
                Text(name).lineLimit(1).help(name)
                Spacer(minLength:2)
                Text(battery).foregroundStyle(accent).monospacedDigit().layoutPriority(1)
            }
        }.font(.system(size:12,weight:.medium)).frame(height:30)
    }
}
