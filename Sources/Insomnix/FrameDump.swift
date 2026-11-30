import Metal
import SpriteKit
import UniformTypeIdentifiers

/// Test aid: renders Night Shift levels offscreen, so they can be checked
/// and filmed without a lock on the screen.
///
///   Insomnix --dump-frames DIR SEED...      one contact sheet per seed
///   Insomnix --record DIR SEED SECONDS      PNG frames of one level
///       [--size 960x540] [--fps 20]         at another size or frame rate
///       [--no-clock]                        for footage with no clock drawn on top
///   Insomnix --export-sprites DIR           one PNG per hero
enum FrameDump {
    private static let width = 1280
    private static let height = 720

    /// One sheet per seed: twelve frames, two seconds apart, in reading order.
    static func run(to directory: String, seeds: [UInt64]) {
        for seed in seeds {
            var frames: [CGImage] = []
            let scene = render(seed: seed, seconds: 24, width: width, height: height) { step, frame in
                if step % 120 == 90 { frames.append(frame()) }
            }
            let tile = CGSize(width: width / 2, height: height / 2)
            let context = CGContext(
                data: nil, width: Int(tile.width) * 4, height: Int(tile.height) * 3, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            for (index, frame) in frames.enumerated() {
                let origin = CGPoint(x: CGFloat(index % 4) * tile.width, y: CGFloat(2 - index / 4) * tile.height)
                context.draw(frame, in: CGRect(origin: origin, size: tile))
            }
            write(context.makeImage()!, to: "\(directory)/seed-\(seed).png")
            print("seed \(seed): \(scene.level.biome.title) / \(scene.level.situation.title) / \(scene.level.mutator.title ?? "no mutator"), bugs fixed \(scene.bugsFixed)")
        }
    }

    /// Writes one level as PNG frames for a video. The game steps sixty times a
    /// second, so `fps` must divide 60.
    ///
    /// A render at the final size keeps every art pixel sharp. A downscaled
    /// render blurs the pixel edges.
    ///
    /// The lock screen draws its clock over the scene, so the scene keeps the
    /// clock area clear. Footage with no clock on top turns that off.
    static func record(
        to directory: String, seed: UInt64, seconds: Int,
        size: (width: Int, height: Int)? = nil, fps: Int = 30, hasClock: Bool = true
    ) {
        precondition(fps > 0 && 60 % fps == 0, "--fps must divide 60")
        let size = size ?? (width, height)
        var count = 0
        _ = render(seed: seed, seconds: seconds, width: size.width, height: size.height, hasClock: hasClock) { step, frame in
            guard step % (60 / fps) == 0 else { return }
            count += 1
            write(frame(), to: String(format: "%@/frame-%05d.png", directory, count))
        }
        print("seed \(seed): wrote \(count) frames")
    }

    /// Writes each hero as a PNG, one art pixel per pixel.
    static func exportSprites(to directory: String) {
        for id in AgentID.allCases {
            write(id.art.frame(0).cgImage(), to: "\(directory)/\(id.art.name).png")
        }
    }

    /// Steps one level sixty times a second. `visit` gets each step and a closure that draws its frame.
    private static func render(
        seed: UInt64, seconds: Int, width: Int, height: Int, hasClock: Bool = true,
        visit: (_ step: Int, _ frame: () -> CGImage) -> Void
    ) -> NightShiftScene {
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

        // The HUD of a render shows a Mac that has been awake for a while.
        NightShiftScene.awakeSince = Date(timeIntervalSinceNow: -8_040)
        let scene = NightShiftScene(size: CGSize(width: width, height: height))
        scene.isLive = false
        scene.seed = seed
        scene.hasClock = hasClock
        // Without a view, the resize mode would shrink the scene to nothing.
        scene.scaleMode = .fill
        let renderer = SKRenderer(device: device)
        renderer.scene = scene
        for step in 0..<(seconds * 60) {
            // Every agent has a process, and the load is high.
            if step == 60 { scene.apply(counts: [.claude: 2, .codex: 1, .pi: 1, .cursor: 1, .grok: 1], load: 9) }
            renderer.update(atTime: Double(step) / 60 + 1)
            visit(step) {
                let buffer = queue.makeCommandBuffer()!
                renderer.render(withViewport: CGRect(x: 0, y: 0, width: width, height: height), commandBuffer: buffer, renderPassDescriptor: pass)
                buffer.commit()
                buffer.waitUntilCompleted()
                return image(from: target)
            }
        }
        return scene
    }

    private static func write(_ image: CGImage, to path: String) {
        let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }

    private static func image(from texture: MTLTexture) -> CGImage {
        let width = texture.width
        let height = texture.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
        return context.makeImage()!
    }
}
