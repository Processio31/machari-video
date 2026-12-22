import SwiftUI
import AVFoundation
import WebKit

private struct RenderKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var exportingProgram:Bool {
        get { self[RenderKey.self] }
        set { self[RenderKey.self] = newValue }
    }
}

// Decode from the same AVPlayer timebase as the stage, without capturing the desktop.
final class PlayerFrame {
    weak var item:AVPlayerItem?
    let output = AVPlayerItemVideoOutput(pixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
    var last:CGImage?
    init(_ item:AVPlayerItem) { self.item = item;item.add(output) }
    func image() -> CGImage? {
        guard let item else { return nil }
        let time = item.currentTime()
        if output.hasNewPixelBuffer(forItemTime:time),let frame = output.copyPixelBuffer(forItemTime:time,itemTimeForDisplay:nil) {
            last = RTSPFeed.image(frame)
        }
        return last
    }
    deinit { item?.remove(output) }
}

final class FrameLibrary {
    static let shared = FrameLibrary()
    private var players:[ObjectIdentifier:PlayerFrame] = [:]
    private var pages:[URL: NSHashTable<WKWebView>] = [:]
    private var snapshots:[URL:NSImage] = [:]
    private var requests = Set<URL>()
    private var frames:[UUID:CGImage] = [:]
    func player(_ p:AVPlayer) -> CGImage? {
        guard let item = p.currentItem else { return nil }
        let key = ObjectIdentifier(item)
        if players[key]?.item !== item {
            players = players.filter { $0.value.item != nil }
            players[key] = PlayerFrame(item)
        }
        return players[key]?.image()
    }
    func register(_ view:WKWebView,_ url:URL) {
        if pages[url] == nil { pages[url] = NSHashTable.weakObjects() }
        pages[url]?.add(view)
    }
    func page(_ url:URL) -> NSImage? {
        if !requests.contains(url),let view = pages[url]?.allObjects.first(where: { $0.window != nil && $0.bounds.width > 0 }) {
            requests.insert(url)
            view.takeSnapshot(with:nil) { [weak self] image,_ in
                self?.requests.remove(url)
                if let image { self?.snapshots[url] = image }
            }
        }
        return snapshots[url]
    }
    func keyed(_ g:Graphic,_ frame:CGImage?) -> CGImage? {
        guard g.key != .off,let frame else { return frame }
        if pending.insert(g.id).inserted {
            DispatchQueue.global(qos:.userInitiated).async {
                let image = Matte.process(frame,g,movie:true)
                DispatchQueue.main.async {
                    self.frames[g.id] = image ?? frame
                    self.pending.remove(g.id)
                }
            }
        }
        return frames[g.id]
    }
    private var pending = Set<UUID>()
}

struct ExportVideo:View {
    let player:AVPlayer
    var g:Graphic? = nil
    var body:some View {
        let image = FrameLibrary.shared.player(player)
        if let frame = g.map({ FrameLibrary.shared.keyed($0,image) }) ?? image {
            if g?.aspect == false { Image(decorative:frame,scale:1).resizable() }
            else { Image(decorative:frame,scale:1).resizable().scaledToFit() }
        }
    }
}
struct OutputPage:View {
    let url:URL
    @Environment(\.exportingProgram) var export
    var body:some View {
        if export {
            if let snapshot = FrameLibrary.shared.page(url) { Image(nsImage:snapshot).resizable() }
        } else { WebGraphic(url:url).id(url).allowsHitTesting(false) }
    }
}
struct ExportOverlay:View {
    let g:Graphic
    let leaving:Date?
    @ViewBuilder var body:some View {
        let p = g.speed > 0 ? min(1,max(0,Date().timeIntervalSince(leaving ?? g.start)/g.speed)) : 1
        let t = leaving == nil ? p : 1-p
        let motion = leaving == nil ? g.enter:g.leave
        let view = GraphicView(g:g).offset(x:g.x*1920,y:g.y*1080)
        switch motion {
        case .none: if leaving == nil { view }
        case .left: view.offset(x:-g.w*1920*(1-t)).opacity(t)
        case .rise: view.offset(y:g.h*1080*(1-t)).opacity(t)
        case .dissolve: view.opacity(t)
        case .zoom: view.scaleEffect(max(0.001,t)).opacity(t)
        default: view.modifier(MotionMask(phase:t,motion:motion))
        }
    }
}

@MainActor final class ProgramRender {
    let width:Int, height:Int
    private var pool:CVPixelBufferPool?
    init(width:Int,height:Int) {
        self.width = width;self.height = height
        let attrs:[String:Any] = [kCVPixelBufferWidthKey as String:width,kCVPixelBufferHeightKey as String:height,
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String:true,kCVPixelBufferIOSurfacePropertiesKey as String:[:],
            kCVPixelBufferCGImageCompatibilityKey as String:true,kCVPixelBufferCGBitmapContextCompatibilityKey as String:true]
        CVPixelBufferPoolCreate(nil,nil,attrs as CFDictionary,&pool)
    }
    func render() -> CVPixelBuffer? {
        guard let pool else { return nil }
        var pixel:CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil,pool,&pixel) == kCVReturnSuccess, let pixel else { return nil }
        if MetalProgram.shared.composite(into:pixel) {return pixel}
        let view = ProgramPicture().booth().environment(\.exportingProgram,true)
            .environment(\.colorScheme,.dark).frame(width:CGFloat(width),height:CGFloat(height))
        let renderer = ImageRenderer(content:view)
        renderer.isOpaque = true
        CVPixelBufferLockBaseAddress(pixel,[])
        defer { CVPixelBufferUnlockBaseAddress(pixel,[]) }
        guard let ctx = CGContext(data:CVPixelBufferGetBaseAddress(pixel),width:width,height:height,bitsPerComponent:8,
            bytesPerRow:CVPixelBufferGetBytesPerRow(pixel),space:CGColorSpaceCreateDeviceRGB(),
            bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
        renderer.render { _,draw in draw(ctx) }
        return pixel
    }
}
