// Draws AppIcon.icns: swift icon.swift <output.icns>. The same yellow tile as app.ico, on Apple's icon grid.
import AppKit

let set = FileManager.default.temporaryDirectory.appendingPathComponent("BoardingMusic.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ size in [(size, 1), (size, 2)] }) {
    let pixels = points * scale, unit = CGFloat(pixels) / 1024
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor(srgbRed: 1, green: 199 / 255, blue: 44 / 255, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit), xRadius: 185 * unit, yRadius: 185 * unit).fill()
    NSColor(srgbRed: 23 / 255, green: 25 / 255, blue: 28 / 255, alpha: 1).setFill()
    let play = NSBezierPath()
    play.move(to: NSPoint(x: 392 * unit, y: 727 * unit))
    play.line(to: NSPoint(x: 752 * unit, y: 512 * unit))
    play.line(to: NSPoint(x: 392 * unit, y: 297 * unit))
    play.close()
    play.fill()
    try bitmap.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
let tool = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", CommandLine.arguments[1]])
tool.waitUntilExit()
exit(tool.terminationStatus)
