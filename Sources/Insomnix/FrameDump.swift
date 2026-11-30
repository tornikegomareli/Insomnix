import Metal
import SpriteKit
import UniformTypeIdentifiers

/// Test aid: `Insomnix --dump-frames DIR SEED...` renders one Night Shift
/// level per seed offscreen and writes a contact sheet for each. The levels
/// can then be checked without a lock on the screen.
enum FrameDump {
    private static let width = 1280
    private static let height = 720

    /// One sheet per seed: twelve frames, two seconds apart, in reading order.
    static func run(to directory: String, seeds: [UInt64]) {
        let device = MTLCreateSystemDefaultDevice()!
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

        for seed in seeds {
            let scene = NightShiftScene(size: CGSize(width: width, height: height))
            scene.isLive = false
            scene.seed = seed
            // Without a view, the resize mode would shrink the scene to nothing.
            scene.scaleMode = .fill
            let renderer = SKRenderer(device: device)
            renderer.scene = scene
            var frames: [CGImage] = []
            for step in 0..<(24 * 60) {
                // Every agent has a process, and the load is high.
                if step == 60 { scene.apply(counts: [.claude: 2, .codex: 1, .pi: 1, .cursor: 1, .grok: 1], load: 9) }
                renderer.update(atTime: Double(step) / 60 + 1)
                guard step % 120 == 90 else { continue }
                let buffer = queue.makeCommandBuffer()!
                renderer.render(withViewport: CGRect(x: 0, y: 0, width: width, height: height), commandBuffer: buffer, renderPassDescriptor: pass)
                buffer.commit()
                buffer.waitUntilCompleted()
                frames.append(image(from: target))
            }

            let tile = CGSize(width: width / 2, height: height / 2)
            let context = CGContext(
                data: nil, width: Int(tile.width) * 4, height: Int(tile.height) * 3, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            for (index, frame) in frames.enumerated() {
                let origin = CGPoint(x: CGFloat(index % 4) * tile.width, y: CGFloat(2 - index / 4) * tile.height)
                context.draw(frame, in: CGRect(origin: origin, size: tile))
            }
            let url = URL(fileURLWithPath: directory).appendingPathComponent("seed-\(seed).png")
            let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, context.makeImage()!, nil)
            CGImageDestinationFinalize(destination)
            print("seed \(seed): \(scene.level.biome.title) / \(scene.level.situation.title) / \(scene.level.mutator.title ?? "no mutator"), bugs fixed \(scene.bugsFixed)")
        }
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
