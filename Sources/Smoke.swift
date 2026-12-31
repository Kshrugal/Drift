#if DEBUG
import SwiftUI
import ScreenCaptureKit
import AppKit
extension Controller {
    func captureCompositedBar(_ name:String,_ target:NSWindow? = nil) {
        if #available(macOS 14.4,*) {
            Task { @MainActor in
                do {
                    let owned = try await SCShareableContent.currentProcess
                    guard let w = owned.windows.first(where:{Int($0.windowID)==(target ?? self.bar).windowNumber}) else { fatalError("Missing test window "+name) }
                    let config = SCStreamConfiguration()
                    config.width = Int(w.frame.width*2)
                    config.height = Int(w.frame.height*2)
                    config.ignoreShadowsSingleWindow = true
                    config.showsCursor = false
                    let img = try await SCScreenshotManager.captureImage(contentFilter:SCContentFilter(desktopIndependentWindow:w),configuration:config)
                    let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(".build/"+name+".png")
                    try NSBitmapImageRep(cgImage:img).representation(using:.png,properties:[:])!.write(to:url)
                    print("Captured",name)
                } catch { fatalError("Failed test capture "+name+" "+error.localizedDescription) }
            }
        }
    }
    func smokeTest() {
        if CommandLine.arguments.contains("--bench") {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.8) { [self] in
                let seed = (1...20).map { Entry(url:URL(fileURLWithPath:"/Applications/Fixture "+String($0)+".app")) }
                m.running = seed
                m.catalog = (1...500).map { Entry(url:URL(fileURLWithPath:"/Applications/Test "+String($0)+".app")) }
                func p95(_ values:[Double]) -> Double { values.sorted()[Int(ceil(0.95*Double(values.count)))-1] }
                var index = 0
                var search = [Double](), windows = [Double](), query = [Double]()
                @MainActor func run() {
                    let page:Page = index % 2 == 0 ? .search : .windows
                    let begin = ProcessInfo.processInfo.systemUptime
                    display(page)
                    panel.contentView?.layoutSubtreeIfNeeded()
                    let ms = 1000*(ProcessInfo.processInfo.systemUptime-begin)
                    if index >= 2 {
                        if page == .search {
                            search.append(ms)
                            let start = ProcessInfo.processInfo.systemUptime
                            precondition(!m.hits("test 1",files:[]).isEmpty)
                            query.append(1000*(ProcessInfo.processInfo.systemUptime-start))
                        } else { windows.append(ms) }
                    }
                    index += 1
                    m.close()
                    if index == 102 {
                        print("p95 ms, 50 warm layouts per panel, search",p95(search),"windows",p95(windows),"ranking",p95(query))
                        quit()
                    } else { DispatchQueue.main.asyncAfter(deadline:.now()+0.03) { run() } }
                }
                run()
            }
            return
        }
        if CommandLine.arguments.contains("--island-test") {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.45) { [self] in
                m.player.stop()
                prefs.set(true,forKey:"islandEnabled")
                syncNotch()
                guard let n = notch else { fatalError() }
                n.layout.pinned = true
                m.player.track = Track(title:"Night Drive",artist:"Demo",sourceName:"Music",playing:true,duration:240,elapsed:90)
                n.show()
                openSettings()
                settings?.contentView = NSHostingView(rootView:PreferencesView(m:m,controller:self,tab:3))
                func later(_ delay:Double,_ task:@escaping ()->Void) {
                    DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:task)
                }
                later(0.6) {
                    self.captureCompositedBar("playing",n.panel)
                    self.captureCompositedBar("islandsettings",self.settings)
                    print("Frame",n.panel.frame,n.layout.width,n.layout.height)
                }
                later(1.05) {
                    self.m.player.track = Track(title:"A Long Track Title Across the Ocean at Midnight",artist:"A Long Artist Name",album:"Another Album",sourceName:"Long Player Name",playing:false,duration:7802,elapsed:3700)
                    self.m.duration = 1500
                    self.m.remaining = 1500
                    self.m.skin.adaptive = false
                    self.m.skin.tint = RGB(0.91,0.95,1)
                    self.m.skin.accent = RGB(0.12,0.34,0.81)
                    self.m.skin.size = 0.7
                    n.layout.pinned = true
                }
                later(1.6) { self.captureCompositedBar("light",n.panel) }
                later(1.76) { n.layout.timerOpen = true }
                later(1.91) { self.captureCompositedBar("timerIsland",n.panel) }
                later(2.05) {
                    n.layout.timerOpen = false
                    self.m.skin = Skin()
                    self.m.remaining = 0
                    self.m.player.track = Track()
                }
                later(2.55) { self.captureCompositedBar("idle",n.panel) }
                later(2.7) {
                    precondition(n.layout.stage([URL(fileURLWithPath:"/tmp/Example.txt"),URL(fileURLWithPath:"/tmp/Notes.pdf")]))
                }
                later(2.88) { self.captureCompositedBar("stage",n.panel) }
                later(3) {
                    n.layout.staged = []
                    self.m.player.track = Track(title:"Night Drive",artist:"Demo",sourceName:"Music",playing:true,duration:240,elapsed:90)
                    n.layout.pinned = false
                    n.leaveForAction()
                    self.m.skin.size = 1.45
                }
                later(3.55) {
                    self.captureCompositedBar("collapsed",n.panel)
                    print("Collapsed",n.panel.frame)
                    precondition(!n.layout.open && n.panel.frame.height == n.layout.top+2)
                    guard let host = n.panel.contentView?.subviews.first else { fatalError() }
                    precondition(abs(host.frame.midX - n.panel.frame.width/2)<1)
                    precondition(abs(host.frame.maxY - n.panel.frame.height)<1)
                    self.m.skin = Skin()
                }
                later(3.91) {
                    n.layout.pinned = true
                    n.show()
                }
                later(3.95) { self.captureCompositedBar("expanding",n.panel) }
                for i in 0..<5 {
                    later(4.25 + Double(i)*0.15) {
                        n.layout.pinned = false
                        n.leaveForAction()
                    }
                    later(4.32 + Double(i)*0.15) {
                        n.layout.pinned = true
                        n.show()
                    }
                }
                later(5.35) {
                    precondition(n.layout.open && n.panel.frame.height == n.layout.height+24)
                    self.captureCompositedBar("reopened",n.panel)
                    print("Island animation reversals passed")
                }
                later(5.65) {
                    n.layout.pinned = false
                    n.layout.quiet = true
                    n.leaveForAction()
                }
                later(6.05) {
                    precondition(!n.layout.open && n.panel.frame.height == n.layout.top+2)
                    self.settings?.close()
                    prefs.set(false,forKey:"islandEnabled")
                    self.syncNotch()
                    self.quit()
                }
            }
            return
        }

        if CommandLine.arguments.contains("--palette-test") {
            for f in [CGRect(x:-1920,y:0,width:1920,height:1040),CGRect(x:0,y:1080,width:1280,height:720),CGRect(x:3200,y:-600,width:800,height:480)] {
                let rect = Self.searchFrame(in:f)
                precondition(f.contains(rect) && abs(f.midX-rect.midX)<1)
            }
            func send(_ code:UInt16,_ flags:NSEvent.ModifierFlags = []) {
                let ev = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:self.panel.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
                NSApp.sendEvent(ev)
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [self] in
                display(.search)
                print("Search position",panel.frame,"displays",NSScreen.screens.count)
                precondition(panel.frame == currentSearchFrame())
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.9) { [self] in
                captureCompositedBar("keyboard",panel)
                print("Dock hidden",!bar.isVisible,"key",panel.isKeyWindow)
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+1.3) { send(40,.command) }
            DispatchQueue.main.asyncAfter(deadline:.now()+1.6) { [self] in
                precondition(m.actionsOpen)
                print("Actions opened",m.actionsOpen)
                captureCompositedBar("actions",panel)
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+2) { send(53) }
            DispatchQueue.main.asyncAfter(deadline:.now()+2.3) { [self] in
                if let editor = panel.firstResponder as? NSTextView { editor.insertText("driftpreviewfixture",replacementRange:NSRange(location:NSNotFound,length:0)) }
                else { print("No editor") }
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+2.8) { send(125); send(49) }
            DispatchQueue.main.asyncAfter(deadline:.now()+3.7) { [self] in
                precondition(m.previewKey)
                print("Preview open",m.previewKey)
                captureCompositedBar("quick",panel)
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+4.2) { send(53) }
            DispatchQueue.main.asyncAfter(deadline:.now()+4.6) { [self] in
                precondition((panel.firstResponder as? NSTextView)?.string == "driftpreviewfixture" && panel.isKeyWindow)
                print("Query retained",(panel.firstResponder as? NSTextView)?.string == "driftpreviewfixture","key",panel.isKeyWindow)
                quit()
            }
            return
        }

        if CommandLine.arguments.contains("--keytest") {
            DispatchQueue.main.asyncAfter(deadline:.now()+3.0) {
                print("Registered",self.m.spaceActive,"Search key window",self.panel.isKeyWindow,"page",self.m.page)
                self.quit()
            }
            return
        }
        func capture(_ p:NSWindow,_ name:String) {
            guard let v = p.contentView else { fatalError("Missing window "+name) }
            v.layoutSubtreeIfNeeded()
            let b = v.bitmapImageRepForCachingDisplay(in:v.bounds)!
            v.cacheDisplay(in:v.bounds,to:b)
            let dir = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(".build")
            try! b.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name+".png"))
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+1) { [self] in
            precondition(!m.spaceActive && keys.isEmpty)
            var original = Skin()
            original.gap = 13
            var json = try! JSONSerialization.jsonObject(with:JSONEncoder().encode(original)) as! [String:Any]
            json["order"] = ["Search","Future Widget","Apps","Apps"]
            let restored = Skin.decode(try! JSONSerialization.data(withJSONObject:json))
            precondition(restored.order == Widget.allCases && restored.gap == 13)
            var gesture = GestureFilter()
            precondition(gesture.input(dx:49,dy:0,time:0,began:true,precise:true) == .skip(5))
            precondition(gesture.input(dx:49,dy:0,time:0.1,began:false,precise:true) == nil)
            precondition(gesture.input(dx:0,dy:8,time:0.4,began:true,precise:true) == .volume(2))
            m.page = .search
            m.switchList()
            if let app = m.running.first { precondition(!m.hits("@"+app.name,files:[]).isEmpty) }
            precondition(m.hits(">move",files:[]).first?.title.hasPrefix("Move bar") == true)
            m.start(25)
            m.pauseTimer()
            precondition(m.paused && m.remaining == 1500)
            m.extendTimer()
            precondition(m.remaining == 1800 && m.paused)
            m.hits(">resume",files:[]).first?.run()
            precondition(m.deadline != nil && !m.paused)
            m.start(0)
            let stage = Layout()
            let fake = URL(fileURLWithPath:"/tmp/DriftFixture.txt")
            precondition(stage.stage([fake,fake]) && stage.staged == [fake])
            stage.staged = []
            precondition(!stage.showFiles)
            let before = LayoutSnapshot(m)
            m.preset("Essential")
            precondition(!m.visible(.stats))
            before.restore(m)
            precondition(m.skin == before.skin)
            setShield("presentation",true)
            setShield("lock",true)
            setShield("lock",false)
            precondition(m.shielded && notch == nil)
            setShield("presentation",false)
            precondition(!m.shielded)
            print("Private session, presets, actions, timer and shelf passed")
            precondition(Calculation.answer("84 / 7") == "12")
            precondition(Calculation.answer("2*(4+3)") == "14")
            precondition(Calculation.answer("1/0") == nil)
            precondition(Calculation.answer("200*15%") == "30")
            precondition(matchRank("Activity Monitor","am") == 2)
            print("Command Space registered",m.spaceActive,"can post",CGPreflightPostEventAccess())
            precondition(Dock.apply(["autohide":false]))
            precondition(Dock.enable() && Dock.snapshot() == Dock.values)
            precondition(Dock.restore() && Dock.snapshot() == ["autohide":false])
            precondition(Dock.enable())
            precondition(Dock.apply(["autohide":true,"autohide-delay":0.42]))
            precondition(Dock.restore() && Dock.snapshot() == ["autohide":false,"autohide-delay":0.42])
            precondition(Dock.apply(["autohide":false]))
            precondition(Dock.enable())
            Dock.channel?.fileHandleForWriting.closeFile()
            Dock.guardProcess?.waitUntilExit()
            prefs.synchronize()
            precondition(!Dock.active && Dock.snapshot() == ["autohide":false])
            print("Dock test preferences and recovery passed")
            let test = Shelf(), board = NSPasteboard.withUniqueName()
            test.enabled = true
            for i in 1...30 {
                board.clearContents()
                board.setString("Test \(i)",forType:.string)
                test.sample(board)
            }
            precondition(test.clips.count == 25)
            board.clearContents()
            board.setString("Skip",forType:.string)
            board.setData(Data(),forType:.init("org.nspasteboard.ConcealedType"))
            test.sample(board)
            precondition(test.clips.first?.text == "Test 30")
            prefs.set(["test.excluded"],forKey:"skipSources")
            board.clearContents()
            board.setString("test.excluded",forType:.init("org.nspasteboard.source"))
            board.setString("Skip",forType:.string)
            test.sample(board)
            precondition(test.clips.first?.text == "Test 30")
            prefs.removeObject(forKey:"skipSources")
            test.pause(true)
            board.clearContents()
            board.setString("Do not save",forType:.string)
            test.sample(board)
            precondition(test.clips.first?.text == "Test 30")
            test.pause(false)
            test.suspend(true)
            test.sample(board)
            precondition(test.clips.count == 25)
            test.clear()
            precondition(test.clips.isEmpty)
            board.releaseGlobally()
            print("Private pasteboard limits and concealed content passed")
            m.player.stop()
            m.player.track = Track(title:"Night Drive",artist:"Demo",playing:true,duration:240,elapsed:90)
            m.cpu = 17
            DispatchQueue.main.asyncAfter(deadline:.now()+0.45) { [self] in
                capture(bar,"bar")
                captureCompositedBar("native")
                m.sample(true)
                print(Hardware.chip, Hardware.total, m.hardware.used, m.hardware.power, m.hardware.disk)
                precondition(m.hardware.percent > 0 && m.hardware.percent <= 100)
                pop(HardwareCard(m:m),at:bar.frame.midX)
                capture(preview,"hardware")
                pop(MonthView(),at:bar.frame.midX)
                capture(preview,"month")
                endPreview()
                home()
                DispatchQueue.main.asyncAfter(deadline:.now()+0.28) { self.captureCompositedBar("homeLive",self.panel) }
                DispatchQueue.main.asyncAfter(deadline:.now()+0.5) { [self] in
                    capture(panel,"home")
                    display(.search,source:.launch)
                    if let dock = m.dockBounds {
                        precondition(abs(dock.minX - panel.frame.minX - 12) < 1)
                        precondition(abs(panel.frame.minY + 12 - dock.maxY - 9) < 1)
                    }
                    print("Panel frame",panel.frame,"dock",m.dockBounds as Any,"launcher",m.anchor(Widget.launch.id) as Any)
                    precondition(m.hits("timer 25",files:[]).first?.symbol == "timer")
                    precondition(m.hits("task test",files:[]).first?.symbol == "checklist")
                    precondition(m.hits("safari",files:[]).first?.title == "Safari")
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.32) { self.captureCompositedBar("search",self.panel) }
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.6) { [self] in
                        print("apps",m.catalog.count,"running",m.running.count,"shortcuts",keys.count,"key",panel.isKeyWindow)
                        m.close()
                        let edge = NSPoint(x:bar.frame.midX,y:top ? workBounds.maxY : workBounds.minY)
                        let anchor = bar.frame
                        for _ in 0..<100 {
                            fold()
                            checkPointer(at:edge)
                            precondition(!folded && !m.tucked && bar.frame == anchor)
                        }
                        print("100 rapid reversals passed")
                        fold()
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { [self] in
                            precondition(!bar.isVisible)
                            reveal()
                            precondition(bar.isVisible)
                            print("Bar hide and reveal passed")
                            showFor(seconds:0)
                            simulatedPointer = NSPoint(x:bar.frame.midX,y:workBounds.midY)
                            checkPointer()
                            DispatchQueue.main.asyncAfter(deadline:.now()+0.32) {
                                print("Auto-hidden by 320ms:",!self.bar.isVisible,self.folded,self.retract != nil,self.panel.isVisible,self.automatic)
                                self.openSettings()
                                self.m.skin.size = 1.25
                                self.m.skin.gap = 16
                                self.m.skin.iconGap = 6
                                self.m.skin.tint = RGB(0.02,0.15,0.26)
                                self.m.reorder(.date,.launch)
                                precondition(Skin.read().order.first == .date)
                                prefs.set(true,forKey:"islandEnabled")
                                self.syncNotch()
                                self.menu()
                                self.menu()
                                precondition(self.m.player === self.notch?.player)
                                self.notch?.show()
                                DispatchQueue.main.asyncAfter(deadline:.now()+0.75) {
                                    capture(self.settings!,"settings")
                                    capture(self.bar,"custom")
                                    self.captureCompositedBar("scaled")
                                    print("Scaled",self.bar.frame,self.m.dockBounds as Any)
                                    self.pop(MonthView(),at:self.bar.frame.midX)
                                    self.captureCompositedBar("card",self.preview)
                                    capture(self.notch!.panel,"notch")
                                    for i in 1...5 {
                                        let host = NSHostingView(rootView:PreferencesView(m:self.m,controller:self,tab:i))
                                        self.settings?.contentView = host
                                        capture(self.settings!,"settings-\(i)")
                                    }
                                    self.notch?.menuWillOpen(self.notch!.menu)
                                    self.showFor(seconds:5)
                                    DispatchQueue.main.asyncAfter(deadline:.now()+0.45) {
                                        self.endPreview()
                                        self.m.skin.size = 0.70
                                        self.m.skin.adaptive = false
                                        self.m.skin.tint = RGB(0.91,0.95,1)
                                        self.m.skin.accent = RGB(0.12,0.34,0.81)
                                        self.m.skin.alpha = 0.95
                                        DispatchQueue.main.asyncAfter(deadline:.now()+0.25) {
                                            print("Compact",self.bar.frame,self.bar.isVisible,self.folded,self.m.tucked,self.m.scale,self.m.dockBounds as Any)
                                            capture(self.bar,"compact-local")
                                            self.captureCompositedBar("compact")
                                        }
                                    }
                                    prefs.set(false,forKey:"islandEnabled")
                                    self.syncNotch()
                                    self.menu()
                                    print("Shared player, settings, reordering and island passed")
                                    DispatchQueue.main.asyncAfter(deadline:.now()+1.2) {
                                        let skin = self.m.skin
                                        precondition(Skin.read() == skin)
                                        for widget in Widget.allCases { self.m.setVisible(widget,false) }
                                        precondition(self.m.skin.order.filter(self.m.visible).count == 1)
                                        for widget in Widget.allCases { self.m.setVisible(widget,true) }
                                        self.m.skin = Skin()
                                        print("Custom tint, compact scale and last widget checks passed")
                                        self.settings?.close(); self.quit()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
#endif
