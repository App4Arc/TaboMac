// Draws the background of the disk image's window (640x400, and @2x).
//   swift Design/make_dmg_background.swift Design
import AppKit

// Finder can show a tab bar and a path bar, which cover the lowest 68 points. So
// nothing is drawn there.
let size = CGSize(width: 640, height: 400)

func text(_ string: String, _ font: NSFont, top: CGFloat, _ gray: CGFloat) {
    let line = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor(white: gray, alpha: 1)])
    line.draw(at: CGPoint(x: (size.width - line.size().width) / 2, y: size.height - top - line.size().height))
}

for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640 * scale, pixelsHigh: 400 * scale, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size   // in points, so the file says how sharp it is
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGradient(starting: NSColor(red: 0.975, green: 0.975, blue: 0.98, alpha: 1), ending: NSColor(red: 0.91, green: 0.91, blue: 0.93, alpha: 1))!
        .draw(in: CGRect(origin: .zero, size: size), angle: -90)
    // A soft light behind the icon.
    let middle = CGPoint(x: 320, y: size.height - 182)
    NSGradient(starting: NSColor(white: 1, alpha: 0.9), ending: NSColor(white: 1, alpha: 0))!
        .draw(fromCenter: middle, radius: 0, toCenter: middle, radius: 120, options: [])
    text("Double-click to install", .systemFont(ofSize: 24, weight: .bold), top: 36, 0.11)
    text("The setup assistant will guide you through the rest.", .systemFont(ofSize: 13), top: 71, 0.40)
    NSColor(white: 0, alpha: 0.08).setFill()
    CGRect(x: 40, y: size.height - 287, width: size.width - 80, height: 1).fill()
    text("TaboMac  ·  Developed by App4Arc", .systemFont(ofSize: 11.5, weight: .medium), top: 298, 0.40)
    let name = scale == 1 ? "dmg-background.png" : "dmg-background@2x.png"
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name))
}
