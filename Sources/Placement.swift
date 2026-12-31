import SwiftUI
import Carbon

struct AnchorReader:ViewModifier {
    let m:Model
    let key:String
    func body(content:Content)->some View {
        content.onGeometryChange(for:CGRect.self) { $0.frame(in:.global) } action: { frame in
            if frame.width > 0 { m.frames[key] = frame }
        }
    }
}
extension Model {
    func anchor(_ key:String) -> CGRect? {
        guard let frame = frames[key], let bar = (NSApp.delegate as? Controller)?.bar else { return nil }
        return CGRect(x:bar.frame.minX+frame.minX,y:bar.frame.midY-frame.height/2,width:frame.width,height:frame.height)
    }
    var dockBounds:CGRect? {
        let union = skin.order.filter(visible).compactMap { anchor($0.id) }.reduce(CGRect.null) { $0.union($1) }
        return union.isNull ? nil : union
    }
}
extension Controller {
    func aligned(size:CGSize,padding:CGFloat,x:CGFloat,withinDock:Bool) -> CGRect {
        let scale = min(1,workBounds.width/size.width,workBounds.height/size.height)
        let size = CGSize(width:floor(size.width*scale),height:floor(size.height*scale))
        let visual = m.dockBounds ?? bar.frame.insetBy(dx:0,dy:14*m.scale)
        let bounds = withinDock && visual.width >= size.width-2*padding ? visual : workBounds.insetBy(dx:8,dy:0)
        let left = min(bounds.maxX-size.width+padding,max(bounds.minX-padding,x-size.width/2))
        let y = top ? visual.minY-9-size.height+padding : visual.maxY+9-padding
        return NSRect(x:round(max(workBounds.minX,min(left,workBounds.maxX-size.width))),y:round(min(workBounds.maxY-size.height,max(workBounds.minY,y))),width:size.width,height:size.height)
    }
    func positionPanel() {
        if standalone {
            let frame = currentSearchFrame()
            if panel.frame != frame { panel.setFrame(frame,display:true) }
            return
        }
        let x = sourceWidget.flatMap { m.anchor($0.id)?.midX } ?? bar.frame.midX
        let r = aligned(size:CGSize(width:514,height:464),padding:12,x:x,withinDock:true)
        if panel.frame != r { panel.setFrame(r,display:true) }
    }
    func configureSpace() {
        if let old = spaceKey { UnregisterEventHotKey(old); spaceKey = nil }
        SpotlightKey.restore()
        failed.removeAll { $0 == "⌘Space" }
        m.spaceActive = false
        guard !Session.testing, !Session.safe else { return }
        if !prefs.bool(forKey:"useAppleSearch") {
            let result = RegisterEventHotKey(UInt32(kVK_Space),UInt32(cmdKey),EventHotKeyID(signature:0x44524654,id:1),GetApplicationEventTarget(),UInt32(kEventHotKeyExclusive),&spaceKey)
            if result != noErr || !SpotlightKey.suspend() {
                if let spaceKey { UnregisterEventHotKey(spaceKey) }
                spaceKey = nil
                failed.append("⌘Space")
            }
        }
        m.spaceActive = spaceKey != nil
    }
    @objc func toggleSpace() {
        prefs.set(spaceKey != nil,forKey:"useAppleSearch")
        configureSpace()
        menu()
        pulse(.levelChange)
    }
}
