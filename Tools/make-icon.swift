// Machari Broadcast • Run: swift Tools/make-icon.swift [repo root]
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
func draw(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let k = size / 1024
    let scale = NSAffineTransform()
    scale.scale(by: k)
    scale.concat()
    func color(_ rgb: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16)/255, green: CGFloat(rgb >> 8 & 255)/255,
                blue: CGFloat(rgb & 255)/255, alpha: 1)
    }
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 182, yRadius: 182)
    NSGradient(starting: color(0x243450), ending: color(0x060b1e))!.draw(in: tile, angle: -70)
    color(0x384763).setStroke()
    tile.lineWidth = 4
    tile.stroke()

    // Two folded ribbons form the M.
    func ribbon(_ points: [(Int, Int)], _ top: Int, _ bottom: Int) {
        let path = NSBezierPath()
        for (i, point) in points.enumerated() {
            let pt = NSPoint(x: point.0, y: 1024 - point.1)
            if i == 0 { path.move(to: pt) } else { path.line(to: pt) }
        }
        path.close()
        NSGradient(starting: color(top), ending: color(bottom))!.draw(in: path, angle: -90)
    }
    ribbon([(222,740),(222,306),(344,370),(344,740)], 0x00899c, 0x31ffda)
    ribbon([(680,434),(802,434),(802,740),(680,740)], 0x2545b7, 0x769aff)
    ribbon([(222,306),(368,306),(512,480),(512,660)], 0x69ffdf, 0x00b8ed)
    ribbon([(512,480),(626,342),(709,434),(680,464),(512,660)], 0x67dcff, 0x3775ff)
    color(0xff425b).setFill()
    NSBezierPath(ovalIn: NSRect(x: 696, y: 628, width: 116, height: 116)).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let res = root.appendingPathComponent("Resources")
try! draw(1024).representation(using: .png, properties: [:])!.write(to: res.appendingPathComponent("AppIcon-1024.png"))
let set = res.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for (px, name) in [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"), (256, "128x128@2x"), (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x")] {
    try! draw(CGFloat(px)).representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent("icon_\(name).png"))
}
let p = Process(); p.launchPath = "/usr/bin/iconutil"; p.arguments = ["-c", "icns", set.path, "-o", res.appendingPathComponent("AppIcon.icns").path]
p.launch(); p.waitUntilExit()
precondition(p.terminationStatus == 0, "iconutil failed")
try? FileManager.default.removeItem(at: set)
print("wrote \(res.path)/AppIcon.icns")
