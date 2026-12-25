import MachariSuite
import SwiftUI
import CoreImage
import Metal
import CoreVideo

// Use the original SwiftUI layers as textures. Only accelerated effects opt in;
// the reference renderer handles more complex masks, stingers and page snapshots.
@MainActor final class MetalProgram {
    static let shared = MetalProgram()
    private let context = MTLCreateSystemDefaultDevice().map {
        CIContext(mtlDevice:$0,options:[.cacheIntermediates:false,.workingColorSpace:CGColorSpaceCreateDeviceRGB()])
    }
    private var cachedText:(UUID,CIImage)?
    private(set) var rendered = 0
    var available:Bool {context != nil}
    func composite(into buffer:CVPixelBuffer) -> Bool {
        guard let context else {return false}
        let bus = StudioBus.shared, art = Artwork.shared
        let graphics = art.onAir.contains(where:{$0 != nil}) || !art.retiring.isEmpty
        guard graphics || Suite.shared.active || bus.run != nil else {cachedText = nil;return false}
        let w = CGFloat(CVPixelBufferGetWidth(buffer)),h = CGFloat(CVPixelBufferGetHeight(buffer))
        let bounds = CGRect(x:0,y:0,width:w,height:h)
        func texture<V:View>(_ source:V)->CIImage? {
            let view = source.booth().environment(\.exportingProgram,true)
                .environment(\.colorScheme,.dark).frame(width:w,height:h)
            guard let cg = ImageRenderer(content:view).cgImage else {return nil}
            return CIImage(cgImage:cg)
        }
        var result:CIImage
        if let run = bus.run {
            let fx = run.effect
            guard [.fade,.black,.slide,.push,.wipe].contains(fx.style),
                  let a = texture(StudioPicture(source:run.from)),
                  let b = texture(StudioPicture(source:run.to)) else {return false}
            let progress = CGFloat(fx.progress(run.amount))
            let x = fx.direction==0 ? w : fx.direction==1 ? -w : 0
            let y = fx.direction==2 ? -h : fx.direction==3 ? h : 0
            switch fx.style {
            case .fade,.black:
                result = a.applyingFilter("CIDissolveTransition",parameters:[kCIInputTargetImageKey:b,kCIInputTimeKey:progress])
            case .wipe:
                let rect = bounds.offsetBy(dx:x*(progress-1),dy:y*(progress-1)).intersection(bounds)
                result = rect.isEmpty ? a : b.cropped(to:rect).composited(over:a)
            default:
                let front = b.transformed(by:CGAffineTransform(translationX:x*(progress-1),y:y*(progress-1)))
                let back = fx.style == .push ? a.transformed(by:CGAffineTransform(translationX:x*progress,y:y*progress)) : a
                result = front.composited(over:back)
            }
        } else {
            guard let base = texture(StudioPicture(source:bus.live)) else {return false}
            result = base
        }
        if graphics {
            guard let overlay = texture(OnAirGraphics()) else {return false}
            result = overlay.composited(over:result)
        }
        if Suite.shared.active {
            let id = Suite.shared.staticProgramID
            if let cachedText,cachedText.0==id,cachedText.1.extent.size==bounds.size {
                result = cachedText.1.composited(over:result)
            } else {
                guard let text = texture(TextOutput().composite(Date())) else {return false}
                cachedText = id.map{($0,text)}
                result = text.composited(over:result)
            }
        } else {cachedText = nil}
        let target = CIRenderDestination(pixelBuffer:buffer)
        target.colorSpace = CGColorSpaceCreateDeviceRGB()
        do {
            let job = try context.startTask(toRender:result.cropped(to:bounds),to:target)
            _ = try job.waitUntilCompleted()
            rendered += 1
            return true
        } catch {return false}
    }
}
