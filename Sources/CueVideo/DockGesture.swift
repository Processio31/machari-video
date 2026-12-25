import SwiftUI

// All gesture positions use AppKit screen coordinates, including negative origins.
extension NSEvent {
    var dockPoint: NSPoint { window?.convertPoint(toScreen:locationInWindow) ?? NSEvent.mouseLocation }
}

final class DockWindow:NSWindow {
    weak var ownerDesk:StudioWorkspace?
    var module:Module?
    private var trackingTitle = false
    override func sendEvent(_ event:NSEvent) {
        guard let desk = ownerDesk, let key = module else {super.sendEvent(event);return}
        let p = event.locationInWindow
        if event.type == .leftMouseDown, !styleMask.contains(.fullScreen),
           p.y >= contentLayoutRect.maxY, p.y < frame.height-4, p.x > 78, p.x < frame.width-5 {
            guard !desk.layout.frozen,!desk.layout.locked.contains(key) else {return}
            makeKeyAndOrderFront(nil)
            trackingTitle = true
            desk.begin(key,at:event.dockPoint)
            return
        }
        if trackingTitle {
            if event.type == .leftMouseDragged {desk.track(event.dockPoint);return}
            if event.type == .leftMouseUp {
                trackingTitle = false
                desk.finish(event.dockPoint)
                return
            }
        }
        super.sendEvent(event)
    }
}

final class DockGuide:NSView {
    private let title = NSTextField(labelWithString:"")
    func follow(_ name:String,at point:CGPoint) {
        guard bounds.contains(point) else {clearTitle();return}
        if title.superview == nil {
            title.stringValue = "  "+name+"  "
            title.font = .systemFont(ofSize:12,weight:.medium)
            title.textColor = .white
            title.drawsBackground = true
            title.backgroundColor = NSColor(white:0.1,alpha:0.9)
            title.sizeToFit()
            addSubview(title)
        }
        title.setFrameOrigin(CGPoint(x:min(bounds.width-title.frame.width,point.x+14),y:min(bounds.height-title.frame.height,point.y+12)))
    }
    func clearTitle() {title.removeFromSuperview()}
    override var isFlipped:Bool {true}
    override func hitTest(_ point:NSPoint)->NSView? {nil}
    var zones:[CGRect] = [] {didSet {if oldValue != zones {needsDisplay = true}}}
    var target:CGRect? {didSet { if oldValue != target {needsDisplay = true} }}
    override func draw(_ dirtyRect:NSRect) {
        NSColor.systemTeal.withAlphaComponent(0.35).setStroke()
        for rect in zones {
            NSBezierPath(rect:rect.insetBy(dx:2,dy:2)).stroke()
            NSBezierPath(rect:rect.insetBy(dx:rect.width*0.24,dy:rect.height*0.24)).stroke()
        }
        guard let target else {return}
        let shape = NSBezierPath(rect:target.insetBy(dx:1,dy:1))
        NSColor.systemTeal.withAlphaComponent(0.16).setFill()
        shape.fill()
        NSColor.systemTeal.withAlphaComponent(0.58).setStroke()
        shape.stroke()
    }
}
struct GuideLayer:NSViewRepresentable {
    func makeNSView(context:Context)->DockGuide {
        let v = DockGuide()
        StudioWorkspace.shared.guide = v
        return v
    }
    func updateNSView(_ view:DockGuide,context:Context) {}
}

final class TitleGrip:NSView {
    var desk = StudioWorkspace.shared
    var key:Module = .sources
    var movable = true {didSet {if oldValue != movable {window?.invalidateCursorRects(for:self)}}}
    override var mouseDownCanMoveWindow:Bool {false}
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
    override func resetCursorRects() {
        addCursorRect(visibleRect,cursor:movable ? .openHand:.arrow)
    }
    override func mouseDown(with event:NSEvent) {
        desk.begin(key,at:event.dockPoint)
    }
    override func mouseDragged(with event:NSEvent) {desk.track(event.dockPoint)}
    override func mouseUp(with event:NSEvent) {
        guard !desk.finish(event.dockPoint) else {return}
        desk.layout.root = desk.layout.root?.selecting(key)
        if event.clickCount == 2 {desk.zoom = desk.zoom == key ? nil:key}
    }
}
struct DragHandle:NSViewRepresentable {
    let key:Module
    let movable:Bool
    func makeNSView(context:Context)->TitleGrip {TitleGrip()}
    func updateNSView(_ view:TitleGrip,context:Context) {view.key = key;view.movable = movable}
}

struct PanelDrag {
    let key:Module
    let start:CGPoint
    let offset:CGPoint
    let size:CGSize
    let floating:Bool
    var moved = false
}
