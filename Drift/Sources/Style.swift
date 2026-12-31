import SwiftUI

enum Widget:String,Codable,CaseIterable,Identifiable {
    case launch = "Launcher", apps = "Apps", home = "Home & music", clips = "Clipboard", stats = "System", date = "Calendar"
    var id:String { rawValue }
    var icon:String {
        switch self {
        case .launch:return "magnifyingglass"
        case .apps:return "square.grid.2x2"
        case .home:return "waveform"
        case .clips:return "clipboard"
        case .stats:return "cpu"
        case .date:return "calendar"
        }
    }
}
struct RGB:Codable,Equatable {
    var r:Double, g:Double, b:Double
    init(_ r:Double,_ g:Double,_ b:Double) { self.r = r; self.g = g; self.b = b }
    init(_ color:Color) {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .black
        self.init(c.redComponent,c.greenComponent,c.blueComponent)
    }
    var color:Color { Color(red:r,green:g,blue:b) }
}
struct Skin:Codable,Equatable {
    // Optional for compatibility with saved 0.4 themes.
    var adaptive:Bool? = nil
    var followsBackdrop:Bool { adaptive ?? true }
    var size = 1.0
    var gap = 7.0
    var iconGap = 1.0
    var alpha = 0.83
    var tint = RGB(0.045,0.055,0.075)
    var accent = RGB(0.51,0.96,0.81)
    var order = Widget.allCases
    var suppressed:[Widget] = []
    var light:Bool { tint.r*0.25+tint.g*0.65+tint.b*0.1 > 0.62 && alpha > 0.6 }
    static func read() -> Skin { decode(prefs.data(forKey:"barStyle") ?? Data()) }
    static func decode(_ data:Data) -> Skin {
        guard var json = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else { return Skin() }
        for key in ["order","suppressed"] {
            let names = json[key] as? [String] ?? []
            json[key] = names.compactMap { Widget(rawValue:$0 == "Search" ? "Launcher" : $0)?.rawValue }
        }
        guard let cleaned = try? JSONSerialization.data(withJSONObject:json),
              var value = try? JSONDecoder().decode(Skin.self,from:cleaned) else { return Skin() }
        var seen = Set<Widget>()
        value.order = (value.order+Widget.allCases).filter { seen.insert($0).inserted }
        value.size = min(1.45,max(0.7,value.size))
        value.gap = min(26,max(0,value.gap))
        value.iconGap = min(14,max(0,value.iconGap))
        value.alpha = min(1,max(0.05,value.alpha))
        return value
    }
}
private struct SkinKey:EnvironmentKey { static let defaultValue:Skin? = nil }
extension EnvironmentValues {
    var skin:Skin? {
        get { self[SkinKey.self] }
        set { self[SkinKey.self] = newValue }
    }
}
private struct Backdrop:NSViewRepresentable {
    func makeNSView(context:Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view:NSVisualEffectView,context:Context) {}
}

struct Glass:ViewModifier {
    @Environment(\.skin) var skin
    @Environment(\.accessibilityReduceTransparency) var reduce
    @Environment(\.colorScheme) var scheme
    @Environment(\.colorSchemeContrast) var contrast
    let radius:CGFloat
    @ViewBuilder func body(content:Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        let color = skin?.tint.color ?? Color(red:0.06,green:0.075,blue:0.10)
        let opacity = skin?.alpha ?? 0.8
        if reduce || contrast == .increased {
            content.background((scheme == .light ? Color.white : Color.black).opacity(1),in:shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.44)))
        } else if let skin,skin.followsBackdrop {
            if #available(macOS 26.0,*) {
                content.glassEffect(.regular.tint(color.opacity(0.32*opacity)),in:shape)
            } else {
                content.background {
                    Backdrop().clipShape(shape).allowsHitTesting(false)
                    shape.fill(color.opacity(0.4*opacity))
                }.overlay(shape.strokeBorder(.white.opacity(0.23)))
            }
        } else {
            content.background {
                shape.fill(.ultraThinMaterial).opacity(min(1,opacity*0.85))
                shape.fill(color.opacity(opacity))
            }
            .overlay(shape.strokeBorder(LinearGradient(colors:[.white.opacity(0.34),.white.opacity(0.09),.white.opacity(0.21)],startPoint:.topLeading,endPoint:.bottomTrailing)))
            .shadow(color:.black.opacity(0.19),radius:5,y:3)
        }
    }
}
extension Model {
    func visible(_ widget:Widget) -> Bool {
        if skin.suppressed.contains(widget) { return false }
        switch widget {
        case .clips:return !prefs.bool(forKey:"noClips")
        case .date:return !prefs.bool(forKey:"noClock")
        case .stats:return !prefs.bool(forKey:"noCPU") || !prefs.bool(forKey:"noRAM")
        default:return true
        }
    }
    func setVisible(_ widget:Widget,_ on:Bool) {
        if !on && skin.order.filter(visible).count <= 1 { return }
        var new = skin
        new.suppressed.removeAll { $0 == widget }
        switch widget {
        case .clips:prefs.set(!on,forKey:"noClips")
        case .date:prefs.set(!on,forKey:"noClock")
        case .stats:
            prefs.set(!on,forKey:"noCPU")
            prefs.set(!on,forKey:"noRAM")
        default:if !on { new.suppressed.append(widget) }
        }
        skin = new
    }
    func reorder(_ from:Widget,_ to:Widget) {
        guard let a = skin.order.firstIndex(of:from),let b = skin.order.firstIndex(of:to),a != b else { return }
        var order = skin.order
        order.insert(order.remove(at:a),at:b)
        skin.order = order
        pulse()
    }
}
struct Movable:ViewModifier {
    @ObservedObject var m:Model
    let widget:Widget
    @State var target = false
    func body(content:Content) -> some View {
        if m.editing {
            content.allowsHitTesting(false).overlay {
                RoundedRectangle(cornerRadius:20).fill(.white.opacity(0.001))
                    .overlay(RoundedRectangle(cornerRadius:20).strokeBorder(m.skin.accent.color.opacity(target ? 1 : 0.6),style:StrokeStyle(lineWidth:target ? 3 : 1,dash:[4,3])))
                    .draggable("drift-widget-"+widget.rawValue) {
                        Label(widget.rawValue,systemImage:widget.icon).padding(12).glass(16)
                    }
                    .dropDestination(for:String.self) { strings,_ in
                        guard let from = Widget.allCases.first(where:{ "drift-widget-"+$0.rawValue == strings.first }) else { return false }
                        withAnimation(snap) { m.reorder(from,widget) }
                        return true
                    } isTargeted: { target = $0 }
            }
        } else { content }
    }
}

struct SurfaceTheme:ViewModifier {
    @Environment(\.colorScheme) var systemScheme
    let skin:Skin
    func body(content:Content)->some View {
        content.environment(\.skin,skin)
            .environment(\.colorScheme,skin.followsBackdrop ? systemScheme : (skin.light ? .light : .dark))
            .tint(skin.accent.color)
    }
}
extension View {
    func driftSurface(_ skin:Skin)->some View { modifier(SurfaceTheme(skin:skin)) }
}

struct LayoutSnapshot {
    let skin:Skin
    let flags:[Bool]
    static let keys = ["noClock","noClips","noRAM","noCPU","onlyPins"]
    @MainActor init(_ m:Model) {
        skin = m.skin
        flags = Self.keys.map { prefs.bool(forKey:$0) }
    }
    @MainActor func restore(_ m:Model) {
        for (key,value) in zip(Self.keys,flags) { prefs.set(value,forKey:key) }
        m.skin = skin
    }
}
extension Model {
    func preset(_ name:String) {
        var s = skin
        for k in LayoutSnapshot.keys { prefs.set(false,forKey:k) }
        switch name {
        case "Essential": s.suppressed = [.clips,.stats,.home]; s.size = 0.9
        case "Focus": s.suppressed = [.clips,.stats,.date]; s.size = 0.95; prefs.set(true,forKey:"onlyPins")
        default: s.suppressed = []; s.size = 1.05
        }
        skin = s
    }
    func shift(_ widget:Widget,_ delta:Int) {
        guard let i = skin.order.firstIndex(of:widget),skin.order.indices.contains(i+delta) else { return }
        reorder(widget,skin.order[i+delta])
    }
}
struct FitSurface<Content:View>:View {
    let size:CGSize
    @ViewBuilder var content:()->Content
    var body:some View {
        GeometryReader { g in
            let z = g.size.width > 0 && g.size.height > 0 ? min(1,g.size.width/size.width,g.size.height/size.height) : 1
            content().frame(width:size.width,height:size.height).scaleEffect(z,anchor:.topLeading)
        }
    }
}
