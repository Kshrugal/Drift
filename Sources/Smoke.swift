import AppKit

extension Controller {
    func smokeTest() {
        print("Notch",layout.notch,layout.top)
        var f = GestureFilter()
        precondition(f.input(dx:-54,dy:3,time:1,began:true,precise:true) == .skip(4))
        precondition(f.input(dx:-78,dy:17,time:1.1,began:false,precise:true) == nil)
        precondition(f.input(dx:55,dy:1,time:2,began:true,precise:true) == .skip(5))
        precondition(f.input(dx:3,dy:24,time:3,began:true,precise:true) == .volume(2))
        precondition(f.input(dx:90,dy:-12,time:3.1,began:false,precise:true) == .volume(-1))
        precondition(Cue.parse("[00:03.25][00:04.50]test").map(\.time) == [3.25,4.5])
        let volume = AudioOutput()
        precondition(volume.adjust(100,demo:true) == 100 && volume.adjust(-100,demo:true) == 0)
        layout.pinned = true
        show()
        player.preview(true)
        DispatchQueue.main.asyncAfter(deadline: .now()+1) { [self] in
            snapshot("expanded")
            player.send(2)
            precondition(!player.track.playing)
            player.seek(120)
            precondition(player.track.position() == 120)
            player.send(4)
            precondition(player.track.title == "Drift")
            player.send(5)
            layout.open = false
            shrink()
            DispatchQueue.main.asyncAfter(deadline: .now()+1) { [self] in
                snapshot("compact")
                // Reverse in mid-animation before checking the final geometry.
                show()
                DispatchQueue.main.asyncAfter(deadline: .now()+0.12) { [self] in
                    layout.open = false
                    shrink()
                }
                DispatchQueue.main.asyncAfter(deadline: .now()+0.25) { [self] in show() }
                DispatchQueue.main.asyncAfter(deadline: .now()+0.85) { [self] in
                    precondition(layout.open && panel.frame.width == layout.width+30)
                    snapshot("reopened")
                    if CommandLine.arguments.contains("--features") { features() }
                    else { finishTest() }
                }
            }
        }
    }
    func features() {
        layout.lines = true
        battery()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55) { [self] in
            snapshot("lyrics")
            layout.lines = false
            handle(.volume(2))
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+1.0) { [self] in
            snapshot("volume")
            layout.notice = nil
            layout.pinned = false
            layout.open = false
            shrink()
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+1.65) { [self] in handle(.skip(4)) }
        DispatchQueue.main.asyncAfter(deadline:.now()+2.4) { [self] in
            precondition(player.track.title == "Drift")
            snapshot("song")
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+9) { [self] in finishTest() }
    }
    func finishTest() {
        player.preview(false)
        if CommandLine.arguments.contains("--expect-test") {
            precondition(player.track.title == "Is It Broken Yet?" && player.track.duration == 600)
            print("Live track and duration matched")
        }
        print("Live connection offline:",player.offline)
        NSApp.terminate(nil)
    }
    func snapshot(_ name: String) {
        let view = panel.contentView!
        print(name,panel.frame,view.bounds)
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds,to: rep)
        try! rep.representation(using: .png,properties: [:])!.write(to: URL(fileURLWithPath: "build/" + name + ".png"))
    }
}
