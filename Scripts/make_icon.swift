#!/usr/bin/env swift
// Draws the Insomnix app icon, a pixel owl under a night sky, and writes
// Icon.icns and docs/icon.png. Run it from the repository root:
//
//   swift Scripts/make_icon.swift

import AppKit

let grid = 32
var cells = [UInt32?](repeating: nil, count: grid * grid)

func paint(_ color: UInt32, where isInside: (_ x: Double, _ y: Double) -> Bool) {
    for y in 0..<grid {
        for x in 0..<grid where isInside(Double(x) + 0.5, Double(y) + 0.5) {
            cells[y * grid + x] = color
        }
    }
}

func disc(_ centerX: Double, _ centerY: Double, _ radiusX: Double, _ radiusY: Double) -> (Double, Double) -> Bool {
    { x, y in
        let dx = (x - centerX) / radiusX
        let dy = (y - centerY) / radiusY
        return dx * dx + dy * dy <= 1
    }
}

let ink: UInt32 = 0x1A1420
let body: UInt32 = 0xB07A4A
let wing: UInt32 = 0x8A5A34
let belly: UInt32 = 0xE6C9A0
let feather: UInt32 = 0xC9A77A
let beak: UInt32 = 0xFF8A3C

// Ear tufts, then the body with darker wings and a light belly.
for center in [8.0, 24.0] {
    paint(body) { x, y in y > 3 && y < 11 && abs(x - center) < (y - 3) * 0.6 }
}
let isBody = disc(16, 18.5, 11.5, 11.5)
paint(body, where: isBody)
paint(wing) { x, y in isBody(x, y) && abs(x - 16) > 8.4 }
let isBelly = disc(16, 24, 6.5, 6)
paint(belly) { x, y in isBelly(x, y) && isBody(x, y) }
paint(feather) { x, y in isBelly(x, y) && isBody(x, y) && Int(y) % 3 == 0 && (Int(x) + Int(y) / 3) % 3 == 0 }

// Wide eyes that look a little inward.
for (center, look) in [(10.5, 0.5), (21.5, -0.5)] {
    paint(ink, where: disc(center, 14, 6, 6))
    paint(0xFFFFFF, where: disc(center, 14, 5, 5))
    paint(0xFFD23F, where: disc(center + look, 14.2, 3.4, 3.4))
    paint(ink, where: disc(center + look, 14.2, 1.7, 1.7))
    cells[12 * grid + Int(center + look - 1.5)] = 0xFFFFFF
}
paint(beak) { x, y in abs(x - 16) + abs(y - 18.5) * 0.8 <= 1.7 }
for x in [12, 13, 18, 19] { cells[30 * grid + x] = beak }

// A dark outline around the owl.
let filled = cells
for index in cells.indices where filled[index] == nil {
    let x = index % grid
    let neighbors = [x > 0 ? index - 1 : -1, x < grid - 1 ? index + 1 : -1, index - grid, index + grid]
    if neighbors.contains(where: { filled.indices.contains($0) && filled[$0] != nil }) { cells[index] = ink }
}

/// The 1024 px master: a rounded tile with a night sky, a moon, and the owl.
func master() -> CGImage {
    let side = 1024
    let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    context.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
    context.clip()
    let sky = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [CGColor(red: 0.16, green: 0.18, blue: 0.44, alpha: 1), CGColor(red: 0.05, green: 0.06, blue: 0.17, alpha: 1)] as CFArray,
        locations: [0, 1])!
    context.drawLinearGradient(sky, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])

    // The grid starts at the top left of the tile. The context counts from the bottom.
    let cell: CGFloat = 25
    let origin = CGPoint(x: tile.minX + 12, y: tile.maxY - 12)
    func fill(_ x: Double, _ y: Double, _ size: Double, _ color: CGColor) {
        context.setFillColor(color)
        context.fill(CGRect(x: origin.x + x * cell, y: origin.y - (y + size) * cell, width: size * cell, height: size * cell))
    }
    let stars: [(Double, Double, Double)] = [
        (3, 3, 0.5), (27.5, 2.5, 0.5), (29, 9, 0.4), (2, 12, 0.4), (5.5, 7, 0.3), (25, 6.5, 0.3),
        (1.5, 22, 0.4), (30, 20, 0.5), (3.5, 28, 0.3), (28, 27.5, 0.4), (12, 1.5, 0.3), (21, 2, 0.4),
    ]
    for (x, y, size) in stars { fill(x, y, size, CGColor(red: 1, green: 1, blue: 1, alpha: 0.85)) }
    // A crescent between the ear tufts: a disc with a bite out of it.
    for y in 0..<8 {
        for x in 12..<21 {
            let px = Double(x) + 0.5
            let py = Double(y) + 0.5
            let isMoon = (px - 16) * (px - 16) + (py - 3.6) * (py - 3.6) <= 2.3 * 2.3
            let isBite = (px - 17.2) * (px - 17.2) + (py - 3) * (py - 3) <= 2 * 2
            if isMoon, !isBite { fill(Double(x), Double(y), 1, CGColor(red: 1, green: 0.93, blue: 0.7, alpha: 1)) }
        }
    }
    for (index, color) in cells.enumerated() {
        guard let color else { continue }
        let rgb = CGColor(
            red: CGFloat(color >> 16 & 0xFF) / 255, green: CGFloat(color >> 8 & 0xFF) / 255,
            blue: CGFloat(color & 0xFF) / 255, alpha: 1)
        fill(Double(index % grid), Double(index / grid), 1, rgb)
    }
    return context.makeImage()!
}

func write(_ image: CGImage, side: Int, to path: String) {
    let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: path))
}

let image = master()
let iconset = NSTemporaryDirectory() + "Icon.iconset"
try? FileManager.default.removeItem(atPath: iconset)
try! FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    write(image, side: points, to: "\(iconset)/icon_\(points)x\(points).png")
    write(image, side: points * 2, to: "\(iconset)/icon_\(points)x\(points)@2x.png")
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset, "-o", "Icon.icns"]
try! iconutil.run()
iconutil.waitUntilExit()

try! FileManager.default.createDirectory(atPath: "docs", withIntermediateDirectories: true)
write(image, side: 512, to: "docs/icon.png")
print("wrote Icon.icns and docs/icon.png")
