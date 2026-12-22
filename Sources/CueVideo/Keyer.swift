import SwiftUI
import CoreImage
import Vision
import AVFoundation

enum Matte {
    static let context = CIContext(options: [.cacheIntermediates: false])
    static let kernel = CIColorKernel(source: """
        kernel vec4 matte(__sample s, vec3 key, float t, float feather, float spill, float luma) {
            vec4 c = unpremultiply(s);
            float y = dot(c.rgb, vec3(0.2126,0.7152,0.0722));
            float d = mix(distance(c.rgb,key), y, luma);
            float a = smoothstep(t, t+feather, d);
            float leak = max(0.0, dot(c.rgb-vec3(y), key));
            c.rgb = clamp(c.rgb - key*leak*spill*(1.0-luma), 0.0, 1.0);
            c.a *= a;
            return premultiply(c);
        }
        """)
    static func process(_ input: CGImage, _ g: Graphic, movie: Bool) -> CGImage? {
        let ci = CIImage(cgImage: input)
        let result: CIImage
        switch g.key {
        case .off: return input
        case .chroma, .luma:
            let rgb = UInt32(g.keyColor.dropFirst(), radix: 16) ?? 0x00ff00
            let key = CIVector(x: CGFloat(rgb >> 16 & 255)/255, y: CGFloat(rgb >> 8 & 255)/255, z: CGFloat(rgb & 255)/255)
            guard let filtered = kernel?.apply(extent: ci.extent, arguments: [ci, key, g.threshold, max(g.softness,0.001), g.spill, g.key == .luma ? 1.0 : 0.0]) else { return nil }
            result = filtered
        case .subject:
            let handler = VNImageRequestHandler(cgImage: input)
            let buffer: CVPixelBuffer
            if movie {
                let request = VNGeneratePersonSegmentationRequest()
                request.qualityLevel = .fast
                request.outputPixelFormat = kCVPixelFormatType_OneComponent8
                guard (try? handler.perform([request])) != nil, let mask = request.results?.first?.pixelBuffer else { return nil }
                buffer = mask
            } else {
                let request = VNGenerateForegroundInstanceMaskRequest()
                guard (try? handler.perform([request])) != nil, let observation = request.results?.first,
                      let mask = try? observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler) else { return nil }
                buffer = mask
            }
            let mask = CIImage(cvPixelBuffer: buffer)
            let resized = mask.transformed(by: .init(scaleX: ci.extent.width/mask.extent.width, y: ci.extent.height/mask.extent.height))
            result = ci.applyingFilter("CIBlendWithMask", parameters: [kCIInputMaskImageKey:resized,
                kCIInputBackgroundImageKey: CIImage.empty()])
        }
        return context.createCGImage(result, from: ci.extent)
    }
}

final class FrameKey: ObservableObject {
    @Published var output: CGImage?
    @Published var failed = false
    private var busy = false
    private var pending: (CGImage,Graphic)?
    func apply(_ image: CGImage, _ g: Graphic, movie: Bool) {
        if busy { if !movie { pending = (image,g) }; return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let frame = Matte.process(image, g, movie: movie)
            DispatchQueue.main.async {
                self.failed = frame == nil
                self.output = frame ?? image
                self.busy = false
                if let (next, settings) = self.pending {
                    self.pending = nil
                    self.apply(next, settings, movie: false)
                }
            }
        }
    }
}

struct KeyedStill: View {
    let image: NSImage
    let graphic: Graphic
    @StateObject private var filter = FrameKey()
    var body: some View {
        Group {
            if graphic.key != .off, let output = filter.output {
                Image(decorative: output, scale: 1).resizable()
            } else { Image(nsImage: image).resizable() }
        }.aspectRatio(graphic.aspect ? image.size.width / max(1, image.size.height) : nil, contentMode: .fit)
        .onChange(of: graphic, initial: true) { _, g in
            if g.key != .off, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                filter.apply(cg, g, movie: false)
            }
        }
    }
}

struct KeyedMovie: View {
    let player: AVPlayer
    let graphic: Graphic
    @StateObject private var filter = FrameKey()
    @State private var output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    var body: some View {
        Color.clear.overlay {
            if let frame = filter.output {
                Image(decorative: frame, scale: 1).resizable().scaledToFit()
            }
        }
        .onAppear { player.currentItem?.add(output) }
        .onDisappear { player.currentItem?.remove(output) }
        .onReceive(Timer.publish(every: 1/60, on: .main, in: .common).autoconnect()) { _ in
            let time = player.currentTime()
            if output.hasNewPixelBuffer(forItemTime: time),
               let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
                let input = CIImage(cvPixelBuffer: buffer)
                if let frame = Matte.context.createCGImage(input, from: input.extent) {
                    filter.apply(frame, graphic, movie: true)
                }
            }
        }
    }
}
