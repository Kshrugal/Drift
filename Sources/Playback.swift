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

final class Playback: ObservableObject {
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
        guard !ended else { return }
        let p = process(["stream", "--micros", "--debounce=55",
                         "--experimental-peculiar-debounce:com.tidal.desktop=1000"])
        stream = p
        let pipe = Pipe()
        p.standardOutput = pipe
        do { try p.run() } catch { retry(); return }
        DispatchQueue.global(qos: .userInitiated).async {
            var buffer = Data()
            var state = [String: Any]()
            var artwork: CGImage?
            var accent = NSColor.systemTeal
            while true {
                let bytes = pipe.fileHandleForReading.availableData
                if bytes.isEmpty { break }
                buffer.append(bytes)
                while let end = buffer.firstIndex(of: 10) {
                    let line = buffer[..<end]
                    buffer.removeSubrange(...end)
                    autoreleasepool {
                        guard let event = try? JSONSerialization.jsonObject(with: line) as? [String:Any],
                              let delta = event["payload"] as? [String:Any] else { return }
                        let full = event["diff"] as? Bool != true
                        if full { state.removeAll() }
                        for (key,value) in delta where key != "artworkData" {
                            state[key] = value is NSNull ? nil : value
                        }
                        if full || delta["artworkData"] != nil {
                            artwork = nil
                            accent = .systemTeal
                            if let base64 = delta["artworkData"] as? String,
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
                        DispatchQueue.main.async {
                            guard self.stream === p else { return }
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
                    }
                }
            }
            DispatchQueue.main.async { if self.stream === p { self.retry() } }
        }
    }
    private static func color(_ image: CGImage) -> NSColor {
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
    private func retry() {
        guard !ended else { return }
        offline = true
        live = Track()
        if !demo { track = live }
        DispatchQueue.main.asyncAfter(deadline: .now()+8) { self.start() }
    }
    func stop() {
        ended = true
        if stream?.isRunning == true { stream?.terminate() }
    }
    func preview(_ enabled: Bool) {
        demo = enabled
        track = enabled ? Track(title: ["Afterglow","Drift","Blue Hour"][index], artist: "Cadence", album: "Silent Preview", sourceName: "Preview",
                                playing: true,duration: 243,elapsed: 72,tint: [.orange,.mint,.cyan][index]) : live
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
        } else { try? process(["send",String(id),"--force"]).run() }
    }
    func seek(_ value: Double) {
        track.elapsed = value
        track.date = Date()
        if !demo { try? process(["seek",String(Int(value * 1e6))]).run() }
    }
}
