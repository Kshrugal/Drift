import SwiftUI
import ImageIO

struct Track {
    var title = ""
    var artist = ""
    var bundle = ""
    var album = ""
    var source: NSRunningApplication?
    var icon: NSImage?
    var sourceName = ""
    var playing = false
    var duration = 0.0
    var elapsed = 0.0
    var date = Date()
    var rate = 1.0
    var cover: NSImage?
    var tint = Color(red: 0.52, green: 0.82, blue: 1)
    var active: Bool { !title.isEmpty }
    func position(_ now: Date = Date()) -> Double {
        min(duration, max(0, elapsed + (playing ? now.timeIntervalSince(date) * rate : 0)))
    }
}

@MainActor final class Playback: ObservableObject {
    @Published var visible = true
    @Published var track = Track()
    @Published var offline = false
    @Published var demo = false
    private var live = Track()
    private var stream: Process?
    private var index = 0
    private var ended = false
    private func process(_ args: [String]) -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [Bundle.main.resourcePath! + "/mediaremote-adapter.pl",
                       Bundle.main.privateFrameworksPath! + "/MediaRemoteAdapter.framework"] + args
        return p
    }

    func start() {
        guard !ended, stream == nil, !prefs.bool(forKey:"noMedia") else { return }
        pending?.cancel()
        let p = process(["stream", "--micros", "--debounce=55",
                         "--experimental-peculiar-debounce:com.tidal.desktop=1000"])
        stream = p
        let pipe = Pipe()
        p.standardOutput = pipe
        do { try p.run() } catch { retry(); return }
        let mailbox = LatestTrack { [weak self] next in
            guard let self, self.stream === p else { return }
            self.accept(next)
        }
        DispatchQueue.global(qos: .utility).async {
            let stats = Self.read(pipe.fileHandleForReading) { snapshot in
                mailbox.offer(snapshot)
            }
            DispatchQueue.main.async {
                guard self.stream === p else { return }
                self.lastStats = stats
                self.retry()
            }
        }
    }
    private func accept(_ snapshot:Track) {
        failures = 0
        self.offline = false
        var next = snapshot
        if self.live.bundle == next.bundle, let source = self.live.source, !source.isTerminated {
            next.source = source
            next.icon = self.live.icon
            next.sourceName = self.live.sourceName
        } else if !next.bundle.isEmpty {
            let source = NSRunningApplication.runningApplications(withBundleIdentifier: next.bundle).first
            next.source = source
            next.icon = source?.icon
            next.sourceName = source?.localizedName ?? ""
        }
        self.live = next
        if !self.demo { self.track = next }
    }
    private(set) var lastStats = StreamStats()
    struct StreamStats {
        var bytes = 0, events = 0, largest = 0, skipped = 0
    }
    nonisolated static func read(_ input:FileHandle, limit:Int = 12*1024*1024, emit:(Track)->Void) -> StreamStats {
        var stats = StreamStats()
        var buffer = Data()
        var dropping = false
        var state = [String:Any]()
        var artwork:CGImage?
        var accent = NSColor.systemTeal
        let keys:Set<String> = ["title","artist","album","bundleIdentifier","parentApplicationBundleIdentifier","playing","durationMicros","elapsedTimeMicros","timestampEpochMicros","playbackRate"]
        func parse(_ line:Data) {
            guard let event = try? JSONSerialization.jsonObject(with: line) as? [String:Any],
                  let delta = event["payload"] as? [String:Any] else { return }
            let full = event["diff"] as? Bool != true
            if full { state.removeAll() }
            for (key,value) in delta where keys.contains(key) {
                if let str = value as? String { state[key] = String(str.prefix(4096)) }
                else { state[key] = value as? NSNumber }
            }
            if full || delta["artworkData"] != nil {
                artwork = nil
                accent = .systemTeal
                if let base64 = delta["artworkData"] as? String, base64.utf8.count <= 8*1024*1024,
                   let data = Data(base64Encoded: base64),
                   let source = CGImageSourceCreateWithData(data as CFData, nil) {
                    artwork = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 220,
                        kCGImageSourceShouldCacheImmediately: true
                    ] as CFDictionary)
                    if let image = artwork { accent = Self.color(image) }
                }
            }
            func seconds(_ key: String) -> Double? {
                (state[key] as? NSNumber).map { $0.doubleValue / 1e6 }
            }
            let bundle = (state["parentApplicationBundleIdentifier"] ?? state["bundleIdentifier"]) as? String ?? ""
            let snapshot = Track(title: state["title"] as? String ?? "",
                artist: state["artist"] as? String ?? "",
                bundle: bundle, album: state["album"] as? String ?? "", playing: state["playing"] as? Bool ?? false,
                duration: min(1e8,max(0,seconds("durationMicros") ?? 0)),
                elapsed: seconds("elapsedTimeMicros") ?? 0,
                date: seconds("timestampEpochMicros").map(Date.init(timeIntervalSince1970:)) ?? Date(),
                rate: state["playbackRate"] as? Double ?? 1,
                cover: artwork.map { NSImage(cgImage: $0, size: .zero) }, tint: Color(nsColor: accent))
            stats.events += 1
            emit(snapshot)
        }
        while true {
            let bytes = autoreleasepool { input.availableData }
            if bytes.isEmpty { return stats }
            stats.bytes += bytes.count
            var start = bytes.startIndex
            while start < bytes.endIndex {
                let end = bytes[start...].firstIndex(of:10) ?? bytes.endIndex
                if !dropping {
                    if buffer.count + end - start > limit {
                        stats.skipped += 1
                        buffer = Data()
                        dropping = true
                    } else { buffer.append(bytes[start..<end]) }
                }
                if end < bytes.endIndex {
                    if !dropping && !buffer.isEmpty {
                        stats.largest = max(stats.largest,buffer.count)
                        autoreleasepool { parse(buffer) }
                    }
                    buffer = Data()
                    dropping = false
                }
                start = end+1
            }
        }
    }
    nonisolated private static func color(_ image: CGImage) -> NSColor {
        guard let ctx = CGContext(data: nil,width: 1,height: 1,bitsPerComponent: 8,bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return .white }
        ctx.interpolationQuality = .high
        ctx.draw(image,in: CGRect(x: 0,y: 0,width: 1,height: 1))
        let rgb = NSColor(srgbRed: CGFloat(pixels[0])/255, green: CGFloat(pixels[1])/255,
                          blue: CGFloat(pixels[2])/255, alpha: 1)
        return NSColor(hue: rgb.hueComponent, saturation: min(0.62,rgb.saturationComponent * 1.4),
                       brightness: 1,alpha: 1)
    }
    private var failures = 0
    private var pending:DispatchWorkItem?
    func reconnect() {
        stop()
        ended = false
        failures = 0
        start()
    }
    private func retry() {
        if stream?.isRunning == true { stream?.terminate() }
        stream = nil
        guard !ended else { return }
        offline = true
        live = Track()
        if !demo { track = live }
        let item = DispatchWorkItem { [weak self] in self?.start() }
        pending = item
        failures = min(7,failures+1)
        DispatchQueue.main.asyncAfter(deadline:.now()+Double(2 << failures),execute:item)
    }
    func stop() {
        ended = true
        pending?.cancel()
        live = Track()
        track = live
        demo = false
        offline = false
        if stream?.isRunning == true { stream?.terminate() }
        stream = nil
    }
    func preview(_ enabled: Bool) {
        demo = enabled
        track = enabled ? Track(title: ["Afterglow","Drift","Blue Hour"][index], artist: "Drift", album: "Silent Preview", sourceName: "Preview",
                                playing: true,duration: 243,elapsed: 72,tint: [.orange,.mint,.cyan][index]) : live
    }
    private func command(_ args:[String]) -> Bool {
        guard !ended, !offline, !prefs.bool(forKey:"noMedia") else { return false }
        let p = process(args)
        p.terminationHandler = { [weak self] child in
            if child.terminationStatus != 0 { Task { @MainActor [weak self] in self?.offline = true } }
        }
        do { try p.run(); return true } catch { offline = true; return false }
    }
    func send(_ id: Int) {
        if demo {
            if id == 2 {
                track.elapsed = track.position()
                track.date = Date()
                track.playing.toggle()
            } else {
                index = (index + (id == 4 ? 1 : 2)) % 3
                preview(true)
            }
        } else { _ = command(["send",String(id),"--force"]) }
    }
    func seek(_ value: Double) {
        guard value.isFinite, (0...1e8).contains(value), demo || command(["seek",String(Int(value * 1e6))]) else { return }
        track.elapsed = value
        track.date = Date()

    }
}

// A burst of media deltas must not queue a separate artwork image per UI update.
// All access to latest is under lock. Delivery always runs on the main actor.
private final class LatestTrack: @unchecked Sendable {
    private let lock = NSLock()
    private var latest:Track?
    private let deliver:@MainActor @Sendable (Track)->Void
    init(_ deliver:@escaping @MainActor @Sendable (Track)->Void) { self.deliver = deliver }
    func offer(_ snapshot:Track) {
        lock.lock()
        let schedule = latest == nil
        latest = snapshot
        lock.unlock()
        guard schedule else { return }
        DispatchQueue.main.async {
            self.lock.lock()
            let next = self.latest
            self.latest = nil
            self.lock.unlock()
            if let next { self.deliver(next) }
        }
    }
}
