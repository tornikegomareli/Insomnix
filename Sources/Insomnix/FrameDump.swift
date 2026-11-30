import Metal
import SpriteKit
import UniformTypeIdentifiers

/// Test aid: `Insomnix --dump-frames DIR` renders the Night Shift scene
/// offscreen and writes contact sheets. The animation can then be checked
/// without a lock on the screen.
enum FrameDump {
    private static let width = 1280
    private static let height = 720

    static func run(to directory: String) {
        let scene = NightShiftScene(size: CGSize(width: width, height: height))
        scene.isLive = false
        let device = MTLCreateSystemDefaultDevice()!
        let renderer = SKRenderer(device: device)
        renderer.scene = scene
        let queue = device.makeCommandQueue()!
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let target = device.makeTexture(descriptor: descriptor)!
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.075, green: 0.075, blue: 0.085, alpha: 1)
        pass.colorAttachments[0].storeAction = .store

        // Each event plays once, at its time in seconds.
        var script: [(at: Double, run: () -> Void)] = [
            (1, { scene.apply(counts: [.claude: 3, .codex: 1, .pi: 1, .cursor: 1], load: 36) }),
            (8, { scene.chargeTick() }),
            (9, { scene.tick() }),
            (13, { scene.intruderAlert() }),
            (20, { scene.summonBoss() }),
            (40, { scene.apply(counts: [.claude: 2], load: 3) }),
        ]
        var frames: [CGImage] = []
        for step in 0..<(48 * 60) {
            let time = Double(step) / 60
            while let next = script.first, next.at <= time {
                next.run()
                script.removeFirst()
            }
            renderer.update(atTime: time + 1)
            guard step % 15 == 0 else { continue }
            let buffer = queue.makeCommandBuffer()!
            renderer.render(withViewport: CGRect(x: 0, y: 0, width: width, height: height), commandBuffer: buffer, renderPassDescriptor: pass)
            buffer.commit()
            buffer.waitUntilCompleted()
            frames.append(image(from: target))
        }

        // Twelve frames per sheet, four per second, in reading order.
        let tile = CGSize(width: width / 2, height: height / 2)
        for (sheet, start) in stride(from: 0, to: frames.count, by: 12).enumerated() {
            let context = CGContext(
                data: nil, width: Int(tile.width) * 4, height: Int(tile.height) * 3, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            for (index, frame) in frames[start..<min(start + 12, frames.count)].enumerated() {
                let origin = CGPoint(x: CGFloat(index % 4) * tile.width, y: CGFloat(2 - index / 4) * tile.height)
                context.draw(frame, in: CGRect(origin: origin, size: tile))
            }
            let url = URL(fileURLWithPath: directory).appendingPathComponent(String(format: "sheet-%02d.png", sheet))
            let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, context.makeImage()!, nil)
            CGImageDestinationFinalize(destination)
        }
        print("wrote \((frames.count + 11) / 12) sheets, bugs fixed: \(scene.bugsFixed)")
    }

    private static func image(from texture: MTLTexture) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
        return context.makeImage()!
    }
}
