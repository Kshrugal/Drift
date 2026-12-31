import SwiftUI

var motion:Bool { !workspace.accessibilityDisplayShouldReduceMotion && !prefs.bool(forKey:"calm") }
var snap:Animation? { motion ? .spring(response:0.29,dampingFraction:0.73) : nil }
@MainActor private var lastHover = -1.0
@MainActor func hoverTick() {
    let now = ProcessInfo.processInfo.systemUptime
    guard !prefs.bool(forKey:"quietHover"), !prefs.bool(forKey:"silentTouch"), now-lastHover > 0.12, now-lastFeedback > 0.1 else { return }
    lastHover = now
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment,performanceTime:.now)
}
@MainActor private var lastFeedback = -1.0
@MainActor func pulse(_ pattern:NSHapticFeedbackManager.FeedbackPattern = .generic) {
    let now = ProcessInfo.processInfo.systemUptime
    guard !prefs.bool(forKey:"silentTouch"), now-lastFeedback >= (pattern == .alignment ? 0.09 : 0.04) else { return }
    lastFeedback = now
    NSHapticFeedbackManager.defaultPerformer.perform(pattern,performanceTime:.now)
}
struct Bounce:ButtonStyle {
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && motion ? 0.88 : 1)
            .animation(snap,value:configuration.isPressed)
    }
}
struct Player:View {
    @ObservedObject var player:Playback
    @State var seek:Double?
    var body:some View {
        let track = player.track
        HStack(spacing:12) {
            Button {
                if let app = track.source { app.activate() }
                else { workspace.open(URL(fileURLWithPath:"/System/Applications/Music.app")) }
            } label: {
                if let art = track.cover ?? track.icon {
                    Image(nsImage:art).resizable().scaledToFill().frame(width:48,height:48).clipShape(RoundedRectangle(cornerRadius:10))
                } else { Image(systemName:"music.note").font(.title2).frame(width:48,height:48).background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:10)) }
            }
            VStack(alignment:.leading,spacing:3) {
                Text(track.active ? track.title : "Now Playing").bold().lineLimit(1)
                Text(track.active ? track.artist : "Open Music to get started").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if track.duration > 0 {
                    TimelineView(.periodic(from:.now,by:1)) { t in
                        Slider(value:Binding(get:{seek ?? track.position(t.date)},set:{seek = $0}),in:0...track.duration,onEditingChanged:{ drag in
                            if !drag, let position = seek { player.seek(position); seek = nil }
                        }).controlSize(.mini)
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            ForEach([5,2,4],id:\.self) { id in
                Button { player.send(id); pulse() } label: {
                    Image(systemName:id == 2 ? (track.playing ? "pause.fill" : "play.fill") : (id == 5 ? "backward.fill" : "forward.fill")).font(.title3).frame(width:26,height:32)
                }
            }
        }.buttonStyle(Bounce()).padding(12).background(track.tint.opacity(0.15),in:RoundedRectangle(cornerRadius:18))
        .onChange(of:track.identity) { seek = nil }
        .animation(snap,value:track.title)
    }
}
struct Island:View {
    @Environment(\.skin) var skin
    var mint:Color { skin?.accent.color ?? .mint }
    @ObservedObject var player:Playback
    let compact:Bool
    let remaining:Int
    let time:String
    var body:some View {
        let t = player.track
        HStack(spacing:9) {
            if remaining > 0 {
                Image(systemName:"timer").foregroundStyle(mint)
                Text(time).bold().monospacedDigit().contentTransition(.numericText())
            } else if t.active && !compact {
                if let art = t.cover ?? t.icon {
                    Image(nsImage:art).resizable().scaledToFill().frame(width:28,height:28).clipShape(RoundedRectangle(cornerRadius:8))
                }
                Text(t.title).lineLimit(1).font(.system(size:12,weight:.semibold)).frame(width:88,alignment:.leading)
                Meter(playing:t.playing && player.visible && motion,color:t.tint).frame(width:26,height:22)
            } else {
                Image(systemName:"water.waves").font(.system(size:21,weight:.medium)).foregroundStyle(mint)
                Text("Home").font(.system(size:12,weight:.semibold))
            }
        }.padding(.horizontal,16).frame(height:44)
        .background(LinearGradient(colors:[t.active && !compact ? t.tint.opacity(0.3) : mint.opacity(0.16),.clear],startPoint:.topLeading,endPoint:.bottomTrailing),in:Capsule())
        .glass(24).animation(snap,value:t.active).animation(snap,value:remaining > 0)
    }
}
