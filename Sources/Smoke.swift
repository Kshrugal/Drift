import AppKit

extension Controller {
    func smokeTest() {
        print("Notch",layout.notch,layout.top)
        var f = GestureFilter()
        precondition(f.input(dx:-54,dy:3,time:1,began:true,precise:true) == .skip(4))
        precondition(f.input(dx:-78,dy:17,time:1.1,began:false,precise:true) == nil)
        precondition(f.input(dx:55,dy:1,time:2,began:true,precise:true) == .skip(5))
        precondition(f.input(dx:3,dy:8,time:3,began:true,precise:true) == .volume(2))
        precondition(f.input(dx:90,dy:-4,time:3.1,began:false,precise:true) == .volume(-1))
        precondition(Cue.parse("[00:03.25][00:04.50]test").map(\.time) == [3.25,4.5])
        let volume = AudioOutput()
        volume.change(100,demo:true) { precondition($0 == 100) }
        volume.change(-100,demo:true) { precondition($0 == 0) }
        precondition(f.input(dx:0,dy:4,time:4,began:true,precise:true,fine:true) == nil)
        precondition(f.input(dx:0,dy:8,time:4.1,began:false,precise:true,fine:true) == .volume(1))
        precondition(AudioOutput.matches("WF-1000XM5","wf 1000xm5"))
        precondition(!AudioOutput.matches("Buds","Buds Pro"))
        precondition(AudioOutput.rateLabel(44100) == "44.1 kHz")
        precondition(AudioOutput.rateLabel(96000) == "96 kHz")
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
        outputInfo()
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
        DispatchQueue.main.asyncAfter(deadline:.now()+5.0) { [self] in
            notify(.output("cable.connector","USB DAC · Preview","USB · 96 kHz"),seconds:1.3)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+5.6) { [self] in snapshot("dac") }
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
        precondition(abs(panel.frame.maxY-ceiling) < 0.01)
        let view = panel.contentView!
        precondition(abs(view.subviews[0].frame.maxY-view.bounds.maxY) < 0.01)
        print(name,panel.frame,view.bounds)
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds,to: rep)
        try! rep.representation(using: .png,properties: [:])!.write(to: URL(fileURLWithPath: "build/" + name + ".png"))
    }
}
