import SwiftUI

final class Layout: ObservableObject {
    @Published var peek = false
    @Published var lines = false
    @Published var notice: Notice?
    @Published var open = false
    @Published var pinned = false
    @Published var notch: CGFloat = 180
    @Published var top: CGFloat = 34
    @Published var hardware = true
    var width: CGFloat { max(472, notch + 272) }
    var height: CGFloat { top + 110 }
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
            .background(Circle().fill(.white.opacity(over ? 0.13 : 0)))
            .scaleEffect(configuration.isPressed ? 0.84 : 1)
            .animation(.snappy(duration: 0.18),value: configuration.isPressed)
            .onHover { over = $0 }
    }
}

enum Touch {
    static var enabled: Bool {
        get { !UserDefaults.standard.bool(forKey: "disableHaptics") }
        set { UserDefaults.standard.set(!newValue,forKey: "disableHaptics") }
    }
    static func tick(_ pattern: NSHapticFeedbackManager.FeedbackPattern = .alignment) {
        guard enabled else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern,performanceTime: .now)
    }
}

struct Scrubber: View {
    let track: Track
    let visible: Bool
    let seek: (Double) -> Void
    @State private var drag: Double?
    @State private var over = false
    @AppStorage("totalTime") var total = false
    func clock(_ s: Double) -> String {
        let n = Int(max(0,s))
        return n >= 3600 ? String(format: "%d:%02d:%02d",n/3600,n/60%60,n%60) :
            String(format: "%d:%02d",n/60,n%60)
    }
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1,paused: !visible || !track.playing || drag != nil)) { tick in
            let value = drag ?? track.position(tick.date)
            let wide = track.duration >= 3600
            HStack(spacing: 9) {
                Text(clock(value)).frame(width: wide ? 52 : 32,alignment: .leading)
                GeometryReader { geo in
                    let width = max(1,geo.size.width)
                    let amount = min(width,width * value / max(0.001,track.duration))
                    Capsule().fill(.white.opacity(0.19))
                    .frame(height: over || drag != nil ? 6 : 4)
                    .overlay(alignment: .leading) {
                        Capsule().fill(track.tint).frame(width: amount,height: over || drag != nil ? 6 : 4)
                        Circle().fill(.white).frame(width: 10,height: 10)
                            .offset(x: amount-5).opacity(over || drag != nil ? 1 : 0)
                    }
                    .frame(height: geo.size.height).contentShape(Rectangle())
                    .onHover { over = $0 }
                    .animation(.easeOut(duration: 0.15),value: over)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { event in
                            let next = track.duration * min(1,max(0,event.location.x / width))
                            if let last = drag, last != next, next == 0 || next == track.duration { Touch.tick() }
                            drag = next
                        }
                        .onEnded { _ in
                            if let drag { seek(drag); Touch.tick() }
                            drag = nil
                        })
                }.frame(height: 24)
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
                .foregroundStyle(.white.opacity(0.72))
        }
    }
}

struct Island: View {
    @ObservedObject var player: Playback
    @ObservedObject var layout: Layout
    @Environment(\.accessibilityReduceMotion) var reduce
    @StateObject private var lyrics = Lyrics()
    @AppStorage("lyricsAllowed") private var allowed = false
    @State private var copied = false
    var t: Track { player.track }
    var open: Bool { layout.open }
    var change: AnyTransition {
        if reduce { return .opacity }
        return .asymmetric(insertion:.opacity.combined(with:.offset(y:9)).combined(with:.scale(scale:0.94)),
                           removal:.opacity.combined(with:.offset(y:-7)).combined(with:.scale(scale:0.96)))
    }
    var body: some View {
        let h = layout.top
        let mini = layout.notch + (t.active ? 100 : 18)
        let w = layout.width
        let x = (layout.notch + 40) / 2
        let shape = Outline(width: open ? w : mini,height: open ? layout.height - (layout.peek ? 32 : 0) : h+2)
        let motion: Animation? = reduce ? nil :
            .spring(response: open ? 0.28 : 0.24,dampingFraction: open ? 0.84 : 0.91)
        ZStack(alignment: .top) {
            Color.black
            RadialGradient(colors: [t.tint.opacity(0.23),.clear],center: UnitPoint(x: 0.11,y: 0.78),
                           startRadius: 0,endRadius: 235)
                .mask(LinearGradient(colors: [.clear,.white,.white],startPoint: .top,endPoint: .bottom))
                .opacity(open && t.active ? 1 : 0)
            Group {
                if t.active { details } else { idle }
            }
            .frame(width: w-64,height: layout.height,alignment: .top)
            .scaleEffect(reduce || open ? 1 : 0.9,anchor: .top)
            .offset(y: reduce || open ? 0 : -15)
            .opacity(open ? 1 : 0)
            .animation(.easeOut(duration: open ? 0.13 : 0.08).delay(open && !reduce ? 0.018 : 0),value: open)
            .allowsHitTesting(open).accessibilityHidden(!open)
            if t.active {
                Button {
                    if !open { layout.expand() }
                    else { activate() }
                } label: {
                    ZStack {
                        LinearGradient(colors: [t.tint,.indigo,.black],startPoint: .topLeading,endPoint: .bottomTrailing)
                        Image(systemName: "music.note").font(.system(size: 29,weight: .bold))
                        if let image = t.cover { Image(nsImage: image).resizable().scaledToFill().frame(width: 62,height: 62) }
                    }.frame(width: 62,height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.15)))
                    .id(t.identity).transition(change)
                }.buttonStyle(.plain).help(player.demo ? "Exit Preview" : "Open player")
                    .scaleEffect(open ? 1 : min(h-10,24)/62)
                    .offset(x: open ? -w/2+63 : -x,y: open ? h+2 : (h+1-62)/2)
                Button(action:layout.outputs) {
                    Meter(playing:t.playing,color:t.tint)
                        .frame(width:26,height:22).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Audio output and device settings")
                    .accessibilityLabel("Audio Output")
                    .offset(x: open ? w/2-46 : x,y: (h-21)/2)
            }
        }
        .frame(width: w+30,height: layout.height,alignment: .top)
        .clipShape(shape)
        .background(shape.fill(.black).shadow(color: .black.opacity(open ? 0.32 : 0),radius: 9,y: 5))
        .opacity(!open && !layout.hardware && !t.active ? 0 : 1)
        .frame(height: layout.height+24,alignment: .top)
        .foregroundStyle(.white)
        .animation(motion,value: open)
        .animation(reduce ? nil : .easeInOut(duration: 0.24),value: t.tint)
        .animation(motion,value:layout.peek)
        .animation(.easeInOut(duration:0.18),value:layout.lines)
        .animation(.easeOut(duration:0.09),value:layout.notice != nil)
        .animation(reduce ? .easeOut(duration:0.15) : .spring(response:0.29,dampingFraction:0.89),value:t.identity)
        .preferredColorScheme(.dark)
    }

    func activate() {
        Touch.tick()
        if player.demo { player.preview(false) }
        else { t.source?.activate(options: []) }
    }

    var details: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button(action: activate) {
                    HStack(spacing: 5) {
                        if let icon = t.icon {
                            Image(nsImage: icon).resizable().frame(width: 17,height: 17)
                        } else { Image(systemName: "music.note").foregroundStyle(t.tint) }
                        Text(t.sourceName.isEmpty ? "Now Playing" : t.sourceName)
                            .lineLimit(1).font(.system(size: 11,weight: .semibold))
                    }.foregroundStyle(.white.opacity(0.77))
                }.buttonStyle(.plain).frame(width: (layout.width-layout.notch)/2-42,alignment: .leading)
                Spacer()
                Button {
                    Touch.tick()
                    layout.lines.toggle()
                } label: {
                    Image(systemName:layout.lines ? "quote.bubble.fill" : "quote.bubble")
                        .foregroundStyle(layout.lines ? t.tint : .white.opacity(0.76))
                        .frame(width:25,height:25)
                }.buttonStyle(SoftButton()).help("Synced lyrics")
                Button(action: layout.togglePin) {
                    Image(systemName: layout.pinned ? "pin.fill" : "pin")
                        .foregroundStyle(layout.pinned ? t.tint : .white.opacity(0.68))
                        .frame(width: 25,height: 25)
                }.buttonStyle(SoftButton()).help(layout.pinned ? "Unpin" : "Keep open")
                    .padding(.trailing,35)
            }.frame(height: layout.top)
            HStack(spacing: 10) {
                if layout.lines && open && !layout.peek {
                    if allowed || player.demo {
                        LiveLines(track:t,demo:player.demo,lyrics:lyrics)
                    } else {
                        VStack(alignment:.leading,spacing:4) {
                            Text("Send title and artist to LRCLIB for synced lyrics?").font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
                            Button("Enable Lyrics") { Touch.tick(); allowed = true }
                                .buttonStyle(.plain).foregroundStyle(t.tint)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                } else {
                Button {
                    let text = [t.title,t.artist].filter { !$0.isEmpty }.joined(separator: " — ")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text,forType: .string)
                    Touch.tick()
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now()+1.1) { copied = false }
                } label: {
                    VStack(alignment: .leading,spacing: 3) {
                        Text(t.title).font(.system(size: 16,weight: .semibold))
                        if !t.artist.isEmpty {
                            Text(t.artist).font(.system(size: 13,weight: .medium)).foregroundStyle(.white.opacity(0.8))
                        }
                        if copied || (!t.album.isEmpty && t.album != t.title) {
                            Text(copied ? "Copied" : t.album).font(.system(size: 11.5))
                                .foregroundStyle(copied ? t.tint : .white.opacity(0.57))
                        }
                    }.lineLimit(1).frame(maxWidth: .infinity,alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).help([t.title,t.artist,t.album,"Click to copy track"].filter { !$0.isEmpty }.joined(separator: "\n"))
                    .id(t.identity).transition(change)
                }
                HStack(spacing: 5) {
                    control("backward.fill",5,"Previous")
                    control(t.playing ? "pause.fill" : "play.fill",2,t.playing ? "Pause" : "Play")
                    control("forward.fill",4,"Next")
                }.buttonStyle(SoftButton())
            }.frame(height: 66).padding(.leading,76)
            if let notice = layout.notice {
                Readout(notice:notice).padding(.top,3).transition(change)
            } else if t.duration > 0 {
                Scrubber(track: t,visible: open && !layout.peek,seek: player.seek).id(t.identity).padding(.top,6)
                    .opacity(layout.peek ? 0 : 1)
            } else {
                Text(t.playing ? "Playing" : "Paused").font(.caption).foregroundStyle(.secondary)
                    .frame(height: 30)
            }
        }
    }

    @ViewBuilder var idle: some View {
        if let notice = layout.notice {
            Readout(notice:notice).frame(height:94).padding(.top,layout.top)
        } else {
        HStack(spacing: 13) {
            VStack(alignment: .leading,spacing: 5) {
                Text(player.offline ? "Reconnecting…" : "Nothing Playing").font(.headline)
                Button("Silent Preview") { Touch.tick(); player.preview(true) }
                    .buttonStyle(.plain).foregroundStyle(.cyan)
            }
            Spacer()
            Button(action:layout.outputs) {
                Image(systemName:"airplayaudio").font(.system(size:19)).frame(width:34,height:34)
            }.buttonStyle(SoftButton()).help("Audio Output")
            ForEach(["com.apple.Music","com.spotify.client","com.tidal.desktop"],id: \.self) { id in
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    Button { Touch.tick(); NSWorkspace.shared.open(url) } label: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 42,height: 42)
                    }.buttonStyle(.plain).help(url.deletingPathExtension().lastPathComponent)
                }
            }
        }.frame(height: 92).padding(.top,layout.top)
        }
    }
    func control(_ icon: String,_ id: Int,_ label: String) -> some View {
        Button { Touch.tick(.generic); player.send(id) } label: {
            Image(systemName: icon).font(.system(size: id == 2 ? 19 : 16,weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: id == 2 ? 44 : 35,height: id == 2 ? 44 : 35)
                .background(Circle().fill(.white.opacity(id == 2 ? 0.14 : 0)))
        }.help(label).accessibilityLabel(label)
    }
}

struct Readout: View {
    let notice: Notice
    var body: some View {
        HStack(spacing:9) {
            switch notice {
            case .volume(let value):
                Image(systemName: value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                if let value {
                    GeometryReader { geo in
                        Capsule().fill(.white.opacity(0.2)).overlay(alignment:.leading) {
                            Capsule().fill(.white).frame(width:geo.size.width * CGFloat(value)/100)
                        }
                    }.frame(height:5).transaction { $0.animation = nil }
                    Text("\(value)%").monospacedDigit().frame(width:43)
                } else { Text("No software volume · Use device control") }
            case .output(let icon,let name,let battery):
                Image(systemName:icon).foregroundStyle(.mint)
                Text(name).lineLimit(1).help(name)
                Spacer(minLength:2)
                Text(battery).foregroundStyle(.mint).monospacedDigit().layoutPriority(1)
            }
        }.font(.system(size:12,weight:.medium)).frame(height:30)
    }
}
