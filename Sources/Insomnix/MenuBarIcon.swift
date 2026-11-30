import AppKit

/// The menu bar icon: the eyes of an owl. Open eyes mean the Mac stays awake.
enum MenuBarIcon {
    private static let openEye = ["..XXX..", ".X...X.", "X..XX.X", "X..XX.X", "X.....X", ".X...X.", "..XXX.."]
    private static let closedEye = [".......", ".......", ".......", "X.....X", ".X...X.", "..XXX..", "......."]

    /// An 18 pt template image, drawn at 2x.
    static func image(isAwake: Bool) -> NSImage {
        let eye = isAwake ? openEye : closedEye
        var rows = [String](repeating: "..................", count: 5)
        rows += eye.map { "." + $0 + ".." + $0 + "." }
        rows += ["........XX........"] + [String](repeating: "..................", count: 5)

        let scale = 2
        let side = 18 * scale
        let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(.black)
        for (y, row) in rows.enumerated() {
            for (x, key) in row.enumerated() where key == "X" {
                // Row 0 is the top of the icon, and the context counts from the bottom.
                context.fill(CGRect(x: x * scale, y: side - (y + 1) * scale, width: scale, height: scale))
            }
        }
        let image = NSImage(cgImage: context.makeImage()!, size: NSSize(width: 18, height: 18))
        image.isTemplate = true
        image.accessibilityDescription = isAwake ? "Insomnix, awake" : "Insomnix, sleep allowed"
        return image
    }
}
