// Makes a whole icon from its layers, as an .iconset, for when actool can’t:
//   swiftc Tools/icon/iconset.swift -o build/iconset && build/iconset FOLDER
// (Tools/icon/draw.py draws the layers, and says how they go in icon.json.)
import AppKit

let assets = URL(fileURLWithPath: "Apps/MacApple2/Resources/AppIcon.icon/Assets")
let size = 1024.0, space = CGColorSpace(name: CGColorSpace.sRGB)!
func colour(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
// From the back.
let layers = ["screen", "keys"].map { NSBitmapImageRep(data: try! Data(contentsOf: assets.appendingPathComponent($0 + ".png")))!.cgImage! }

let set = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let n = points * scale, k = Double(n) / size
    let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.scaleBy(x: k, y: k)
    // The Mac's shape: 824 across, in the middle of 1024.
    let box = CGRect(x: 100, y: 100, width: 824, height: 824), shape = CGPath(roundedRect: box, cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: colour(0, 0, 0, 0.35))
    c.addPath(shape); c.setFillColor(colour(0.2, 0.5, 0.34)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(shape); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [colour(0.4, 0.74, 0.54), colour(0.07, 0.3, 0.19)] as CFArray, locations: nil)!, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
    c.setShadow(offset: CGSize(width: 0, height: -8 * k), blur: 20 * k, color: colour(0, 0, 0, 0.5))
    for l in layers { c.draw(l, in: box) }
    c.restoreGState()
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
        .write(to: set.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
