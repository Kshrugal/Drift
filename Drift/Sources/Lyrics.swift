import SwiftUI

extension Track {
    var identity: String { [bundle,title,artist].joined(separator:"\u{1f}") }
}

struct Cue: Equatable {
    var time: Double
    var text: String
    static func parse(_ lrc: String) -> [Cue] {
        var cues: [Cue] = []
        for line in lrc.split(whereSeparator: \.isNewline) {
            var rest = line[...]
            var times: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of:"]") {
                let parts = rest[rest.index(after:rest.startIndex)..<end].split(separator:":")
                guard parts.count == 2,let min = Double(parts[0]),let sec = Double(parts[1]),
                      (0...1440).contains(min),(0..<60).contains(sec) else { break }
                times.append(min*60+sec)
                rest = rest[rest.index(after:end)...]
            }
            let text = rest.trimmingCharacters(in:.whitespaces)
            for time in times { cues.append(Cue(time:time,text:text.isEmpty ? "♫" : text)) }
        }
        return cues.sorted { $0.time < $1.time }
    }
}

@MainActor final class Lyrics: ObservableObject {
    @Published var cues: [Cue] = []
    @Published var message = ""
    private var cache: [String:[Cue]] = [:]
    private struct Match: Decodable {
        let trackName, artistName: String
        let duration: Double?
        let syncedLyrics: String?
    }
    func clear() { cache.removeAll(); cues = []; message = "" }
    func load(_ t: Track, demo: Bool) async {
        cues = []
        message = "Finding synced lyrics…"
        if demo {
            cues = Cue.parse("[00:00]♫\n[01:10]Watch the streetlights flicker on\n[01:15]We follow the river home\n[01:20]♫")
            return
        }
        let key = t.identity + String(Int(t.duration))
        if let hit = cache[key] { cues = hit; message = "No synced lyrics found"; return }
        guard !t.artist.isEmpty else { message = "Artist information unavailable"; return }
        var url = URLComponents(string:"https://lrclib.net/api/search")!
        url.queryItems = [URLQueryItem(name:"track_name",value:t.title),URLQueryItem(name:"artist_name",value:t.artist)]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        guard let endpoint = url.url else { message = "Track unavailable"; return }
        var request = URLRequest(url:endpoint,timeoutInterval:8)
        request.setValue("Drift/\(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "local")",forHTTPHeaderField:"User-Agent")
        do {
            try await Task.sleep(for:.milliseconds(350))
            let (bytes,response) = try await Self.session.bytes(for:request)
            guard response.expectedContentLength <= 2_000_000 else { throw URLError(.dataLengthExceedsMaximum) }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 2_000_000 else { throw URLError(.dataLengthExceedsMaximum) }
                data.append(byte)
            }
            try Task.checkCancellation()
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                message = "Lyrics service unavailable"; return
            }
            let matches = try JSONDecoder().decode([Match].self,from:data)
            let best = matches.filter {
                $0.syncedLyrics != nil && $0.trackName.localizedCaseInsensitiveCompare(t.title) == .orderedSame &&
                $0.artistName.localizedCaseInsensitiveCompare(t.artist) == .orderedSame &&
                (t.duration == 0 || abs(($0.duration ?? 0)-t.duration) < 5)
            }.min { abs(($0.duration ?? 0)-t.duration) < abs(($1.duration ?? 0)-t.duration) }
            let result = Cue.parse(best?.syncedLyrics ?? "")
            if cache.count >= 8 { cache.removeAll(keepingCapacity:true) }
            cache[key] = result
            cues = result
            message = "No synced lyrics found"
        } catch { if !Task.isCancelled { message = "Lyrics unavailable · Try again later" } }
    }
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        return URLSession(configuration:config,delegate:LyricsRedirect(),delegateQueue:nil)
    }()
}

struct LiveLines: View {
    let track: Track
    let demo: Bool
    @ObservedObject var lyrics: Lyrics
    @State private var line = "♫"
    @Environment(\.accessibilityReduceMotion) var reduce
    var body: some View {
        let key = track.identity + String(Int(track.duration))
        VStack(alignment:.leading,spacing:4) {
            Text(track.title).lineLimit(1).font(.caption.weight(.medium)).foregroundStyle(track.tint)
            Text(lyrics.cues.isEmpty ? lyrics.message : line)
                .font(.system(size:15,weight:.semibold)).lineLimit(2).minimumScaleFactor(0.78)
                .id(line).transition(reduce ? .opacity : .opacity.combined(with:.offset(y:5)))
        }.frame(maxWidth:.infinity,alignment:.leading)
        .animation(.easeOut(duration:0.24),value:line)
        .task(id:key) { await lyrics.load(track,demo:demo) }
        .task(id:ClockKey(cues:lyrics.cues,playing:track.playing,date:track.date,elapsed:track.elapsed,rate:track.rate)) {
            while !Task.isCancelled {
                let now = track.position()
                line = lyrics.cues.last(where:{ $0.time <= now+0.01 })?.text ?? "♫"
                guard track.playing, track.rate > 0,now < track.duration,
                      let next = lyrics.cues.first(where:{ $0.time > now+0.01 }) else { break }
                do { try await Task.sleep(for:.seconds(min(86400,(next.time-now)/track.rate))) }
                catch { break }
            }
        }
    }
    private struct ClockKey: Equatable {
        var cues: [Cue]
        var playing: Bool
        var date: Date
        var elapsed,rate: Double
    }
}

private final class LyricsRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(request.url?.scheme == "https" && request.url?.host == "lrclib.net" ? request : nil)
    }
}
