import SpriteKit

/// A level is built from its seed alone: the scenery, the situation, and an
/// optional mutator. The same seed gives the same level.
struct Level {
    enum Biome: Int, CaseIterable {
        case serverRoom, circuitBoard, deepSpace, neonRooftop, garden, lava

        var title: String {
            ["server room", "circuit board", "deep space", "neon rooftop", "branch garden", "prod is on fire"][rawValue]
        }
    }

    enum Situation: Int, CaseIterable {
        case bugHunt, fridayDeploy, bossRush, civilWar, defendTheClock, meteorShower, zombieProcesses, coffeeBreak

        var title: String {
            ["bug hunt", "friday deploy", "boss rush", "civil war", "defend the clock", "meteor shower",
             "zombie processes", "coffee break"][rawValue]
        }

        /// How often bugs spawn, against a normal bug hunt.
        var spawnRate: Double {
            switch self {
            case .fridayDeploy: 2.2
            case .defendTheClock: 1.4
            case .civilWar: 0.25
            default: 1
            }
        }
    }

    enum Mutator: Int, CaseIterable {
        case none, bigHeads, turbo, lowGravity, giantBugs

        var title: String? {
            [nil, "big heads", "turbo", "low gravity", "giant bugs"][rawValue]
        }
    }

    let seed: UInt64
    let biome: Biome
    let situation: Situation
    let mutator: Mutator

    init(seed: UInt64) {
        self.seed = seed
        biome = Biome.allCases[Int(seed % 6)]
        situation = Situation.allCases[Int(seed / 6 % 8)]
        // Half of the levels have no mutator.
        let pick = Int(seed / 48 % 8)
        mutator = pick < 4 ? .none : Mutator.allCases[pick - 3]
    }
}

nonisolated struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &+ 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// A drawing surface of art pixels for floors and props. Row 0 is the top.
struct PixelCanvas {
    let width: Int
    let height: Int
    private var bytes: [UInt8]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        bytes = [UInt8](repeating: 0, count: width * height * 4)
    }

    /// Blends a color over the pixel.
    mutating func set(_ x: Int, _ y: Int, _ rgb: UInt32, alpha: Double = 1) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        let index = (y * width + x) * 4
        let keep = 1 - alpha
        bytes[index] = UInt8(Double(rgb >> 16 & 0xFF) * alpha + Double(bytes[index]) * keep)
        bytes[index + 1] = UInt8(Double(rgb >> 8 & 0xFF) * alpha + Double(bytes[index + 1]) * keep)
        bytes[index + 2] = UInt8(Double(rgb & 0xFF) * alpha + Double(bytes[index + 2]) * keep)
        bytes[index + 3] = UInt8(255 * alpha + Double(bytes[index + 3]) * keep)
    }

    mutating func fill(x: Int, y: Int, width: Int, height: Int, _ rgb: UInt32, alpha: Double = 1) {
        for row in y..<(y + height) {
            for column in x..<(x + width) { set(column, row, rgb, alpha: alpha) }
        }
    }

    /// A horizontal or vertical line.
    mutating func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ rgb: UInt32, alpha: Double = 1) {
        for x in min(x0, x1)...max(x0, x1) {
            for y in min(y0, y1)...max(y0, y1) { set(x, y, rgb, alpha: alpha) }
        }
    }

    /// A blob: a disc whose edge wobbles with the noise.
    mutating func blob(centerX: Int, centerY: Int, radius: Double, seed: UInt64, color: (_ dx: Double, _ dy: Double) -> UInt32) {
        let reach = Int(radius * 1.4) + 1
        for dy in -reach...reach {
            for dx in -reach...reach {
                let angle = atan2(Double(dy), Double(dx))
                let edge = radius * (0.78 + 0.3 * levelNoise(cos(angle) * 2 + 7, sin(angle) * 2 + 7, seed))
                if (Double(dx * dx + dy * dy)).squareRoot() <= edge {
                    set(centerX + dx, centerY + dy, color(Double(dx) / radius, Double(dy) / radius))
                }
            }
        }
    }

    /// Scales the opacity inside a rectangle, with a soft edge of `feather` pixels.
    mutating func fade(x: Int, y: Int, width: Int, height: Int, feather: Int, to strength: Double) {
        for row in max(y - feather, 0)..<min(y + height + feather, self.height) {
            for column in max(x - feather, 0)..<min(x + width + feather, self.width) {
                let outside = max(x - column, column - (x + width - 1), y - row, row - (y + height - 1), 0)
                let factor = strength + (1 - strength) * min(Double(outside) / Double(feather), 1)
                let index = (row * self.width + column) * 4
                for channel in 0..<4 { bytes[index + channel] = UInt8(Double(bytes[index + channel]) * factor) }
            }
        }
    }

    func texture() -> SKTexture {
        let texture = SKTexture(data: Data(bytes), size: CGSize(width: width, height: height), flipped: true)
        texture.filteringMode = .nearest
        return texture
    }

    func image() -> CGImage {
        CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}

nonisolated func levelHash(_ x: Int, _ y: Int, _ seed: UInt64) -> Double {
    var hash = UInt64(bitPattern: Int64(x)) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(bitPattern: Int64(y)) &* 0xC2B2_AE3D_27D4_EB4F ^ seed
    hash ^= hash >> 29
    hash &*= 0xBF58_476D_1CE4_E5B9
    hash ^= hash >> 32
    return Double(hash & 0xFF_FFFF) / Double(0xFF_FFFF)
}

/// Smooth value noise from 0 to 1.
nonisolated func levelNoise(_ x: Double, _ y: Double, _ seed: UInt64) -> Double {
    let x0 = x.rounded(.down)
    let y0 = y.rounded(.down)
    let fx = x - x0
    let fy = y - y0
    let sx = fx * fx * (3 - 2 * fx)
    let sy = fy * fy * (3 - 2 * fy)
    let a = levelHash(Int(x0), Int(y0), seed)
    let b = levelHash(Int(x0) + 1, Int(y0), seed)
    let c = levelHash(Int(x0), Int(y0) + 1, seed)
    let d = levelHash(Int(x0) + 1, Int(y0) + 1, seed)
    return a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy
}

extension NightShiftScene {
    // MARK: Level

    /// Builds the scenery of a new level and starts its situation.
    func beginLevel(seed: UInt64) {
        scenery.removeFromParent()
        scenery = SKNode()
        world.addChild(scenery)
        obstacles = []
        hazards = []
        teamScores = [0, 0]
        level = Level(seed: seed)
        heroScale = level.mutator == .bigHeads ? 1.35 : 1
        speedScale = level.mutator == .turbo ? 1.4 : 1
        gravityScale = level.mutator == .lowGravity ? 0.35 : 1
        bugScale = level.mutator == .giantBugs ? 1.7 : 1
        for hero in heroes {
            hero.tag.colorBlendFactor = 0
            hero.foe = nil
        }

        var random = SeededRandom(seed: seed)
        var floor = PixelCanvas(width: Int((size.width / px).rounded(.up)), height: Int((size.height / px).rounded(.up)))
        floorRows = floor.height
        switch level.biome {
        case .serverRoom: buildServerRoom(&floor, &random)
        case .circuitBoard: buildCircuitBoard(&floor, &random)
        case .deepSpace: buildDeepSpace(&floor, &random)
        case .neonRooftop: buildNeonRooftop(&floor, &random)
        case .garden: buildGarden(&floor, &random)
        case .lava: buildLava(&floor, &random)
        }
        if hasClock {
            // The floor fades out under the clock and the unlock controls, so both stay readable.
            let controlsWidth = Int(size.height * 0.42 / px)
            let controlsHeight = Int(size.height * 0.27 / px)
            floor.fade(
                x: (floor.width - controlsWidth) / 2, y: floor.height - controlsHeight, width: controlsWidth, height: controlsHeight,
                feather: Int(size.height * 0.08 / px), to: 0.12)
            let clockWidth = Int(clockSize.width * 1.2 / px)
            let clockHeight = Int(clockSize.height * 1.9 / px)
            floor.fade(
                x: (floor.width - clockWidth) / 2, y: Int((size.height - clockCenter.y - clockSize.height * 1.2) / px),
                width: clockWidth, height: clockHeight, feather: Int(size.height * 0.07 / px), to: 0.4)
        }
        if let onFloor {
            // The lock screen draws the floor below the clock.
            onFloor(floor.image())
        } else {
            let ground = SKSpriteNode(texture: floor.texture(), size: CGSize(width: CGFloat(floor.width) * px, height: CGFloat(floor.height) * px))
            ground.anchorPoint = .zero
            ground.zPosition = 0.5
            scenery.addChild(ground)
        }
        scenery.alpha = 0
        scenery.run(.fadeIn(withDuration: 0.8))

        eventIn = level.situation == .bossRush ? 12 : 3
        breakUntil = 0
        if level.situation == .coffeeBreak {
            breakUntil = time + 35
            breakPoint = clearPoint(radius: px * 26, &random) ?? CGPoint(x: size.width / 2, y: size.height / 2)
            addProp(coffeeMachine(), at: breakPoint, solid: px * 5)
            teamNames = ("", "")
        } else if level.situation == .civilWar {
            teamNames = [("tabs", "spaces"), ("vim", "emacs"), ("rebase", "merge"), ("rust", "go")].randomElement(using: &random)!
        }
        levelEndsAt = time + .random(in: 360...540)
        showTitle()
    }

    /// A long lock moves on to a fresh level.
    func nextLevel() {
        for bug in bugs { damage(bug, 999, from: .zero) }
        banner("level clear", color: 0x9CCBFF)
        beginLevel(seed: .random(in: 0...UInt64.max))
    }

    private func showTitle() {
        hud.childNode(withName: "title")?.removeFromParent()
        var run = Int(level.seed % 10_000)
        if isLive {
            run = UserDefaults.standard.integer(forKey: "runs") + 1
            UserDefaults.standard.set(run, forKey: "runs")
        }
        var subtitle = level.situation.title
        if let mutator = level.mutator.title { subtitle += " + " + mutator }
        let title = SKNode()
        title.name = "title"
        title.position = CGPoint(x: size.width / 2, y: size.height * 0.58)
        let lines: [(String, CGFloat, UInt32, CGFloat)] = [
            ("run \(run)", textScale * 1.5, 0x9AA0B5, textScale * 20),
            (level.biome.title, textScale * 3, 0xFFFFFF, 0),
            (subtitle, textScale * 2, 0xFFD23F, -textScale * 20),
        ]
        for (text, scale, color, y) in lines {
            let line = label(text, color: color, scale: scale)
            line.position = CGPoint(x: 0, y: y)
            title.addChild(line)
        }
        title.alpha = 0
        title.run(.sequence([
            .wait(forDuration: 0.5),
            .fadeIn(withDuration: 0.25),
            .wait(forDuration: 2.6),
            .fadeOut(withDuration: 0.5),
            .removeFromParent(),
        ]))
        hud.addChild(title)
    }

    // MARK: Situations

    func team(of hero: Hero) -> Int {
        (heroes.firstIndex { $0 === hero } ?? 0) % 2
    }

    func directSituation(_ dt: TimeInterval) {
        eventIn -= dt
        hazards.removeAll { time > $0.until }
        switch level.situation {
        case .bossRush:
            if eventIn <= 0, !bugs.contains(where: { $0.kind == .boss }) {
                eventIn = 45
                summonBoss()
            }
        case .civilWar:
            // Each hero keeps a rival from the other team.
            guard eventIn <= 0 else { break }
            eventIn = 1
            let awake = heroes.filter { isAwake($0) }
            for hero in awake {
                hero.tag.color = SKColor(rgb: team(of: hero) == 0 ? 0xFF8A8A : 0x8AB8FF)
                hero.tag.colorBlendFactor = 1
                guard hero.foe == nil || time >= hero.foeUntil else { continue }
                hero.foe = awake.filter { team(of: $0) != team(of: hero) }.min {
                    $0.node.position.distance(to: hero.node.position) < $1.node.position.distance(to: hero.node.position)
                }
                hero.foeUntil = time + 5
            }
        case .meteorShower:
            if eventIn <= 0 {
                eventIn = .random(in: 1.6...3.5)
                dropMeteor()
            }
        case .coffeeBreak:
            guard breakUntil > 0 else { break }
            if time >= breakUntil {
                breakUntil = 0
                banner("break's over", color: 0xFFD23F)
                for _ in 0..<4 { openPortal(.beetle, at: randomPoint(), count: 3) }
            } else {
                for hero in heroes where isAwake(hero) {
                    if case .patrol = hero.mode { hero.mode = .rally(breakPoint, until: breakUntil) }
                }
                if eventIn <= 0, let hero = heroes.filter({ isAwake($0) }).randomElement() {
                    eventIn = .random(in: 3...6)
                    say(hero, ["one more cup", "decaf? never", "java > javascript", "brb", "who took my mug?"].randomElement()!)
                }
            }
        default:
            break
        }
    }

    /// A shadow grows on the floor, then the rock lands on it.
    private func dropMeteor() {
        let target = randomPoint()
        let radius = px * 16
        hazards.append((target, radius, time + 1.1))
        let shadow = SKSpriteNode(texture: Pixels.disc, size: CGSize(width: px * 5, height: px * 2.5))
        shadow.color = .black
        shadow.colorBlendFactor = 1
        shadow.alpha = 0.45
        shadow.position = target
        shadow.zPosition = 2
        shadow.run(.sequence([.scale(to: 6, duration: 1).eased(.easeIn), .removeFromParent()]))
        world.addChild(shadow)

        let rock = SKSpriteNode(texture: Pixels.disc, size: CGSize(width: px * 7, height: px * 7))
        rock.color = SKColor(rgb: 0x9A6B52)
        rock.colorBlendFactor = 1
        rock.position = target + CGVector(dx: size.height * 0.45, dy: size.height * 0.9)
        rock.zPosition = 35
        let fire = SKSpriteNode(texture: Pixels.glow, size: CGSize(width: px * 22, height: px * 22))
        fire.color = SKColor(rgb: 0xFF7A3C)
        fire.colorBlendFactor = 1
        fire.blendMode = .add
        rock.addChild(fire)
        rock.run(.sequence([
            .move(to: target, duration: 1).eased(.easeIn),
            .run { [unowned self] in
                explode(at: target, color: 0xFF8A4C, scale: 3)
                ring(at: target, radius: radius, color: 0xFFD08A)
                shake(5)
                for hero in heroes where hero.node.position.distance(to: target) < radius {
                    stun(hero, from: (hero.node.position - target).unit, line: ["meteor!", "not again", "ouch"].randomElement())
                }
                for bug in bugs where bug.node.position.distance(to: target) < radius + bug.radius {
                    damage(bug, 6, from: (bug.node.position - target).unit, isHeavy: true)
                }
                let scorch = SKSpriteNode(texture: Pixels.disc, size: CGSize(width: radius * 1.4, height: radius * 0.8))
                scorch.color = .black
                scorch.colorBlendFactor = 1
                scorch.alpha = 0.35
                scorch.position = target
                scorch.zPosition = 1
                scorch.run(.sequence([.wait(forDuration: 8), .fadeOut(withDuration: 6), .removeFromParent()]))
                world.addChild(scorch)
            },
            .removeFromParent(),
        ]))
        world.addChild(rock)
    }

    /// A killed process comes back once.
    func raiseZombie(at point: CGPoint) {
        let grave = label("rip", color: 0x9AA0B5, scale: textScale)
        grave.position = point
        grave.zPosition = 3
        grave.run(.sequence([
            .wait(forDuration: 2.2),
            .run { [unowned self] in
                let zombie = spawn(.beetle, at: point)
                zombie.isZombie = true
                zombie.hp = 1
                zombie.speedScale = 0.55
                zombie.sprite.color = SKColor(rgb: 0x8A4DFF)
                zombie.sprite.colorBlendFactor = 0.6
            },
            .removeFromParent(),
        ]))
        world.addChild(grave)
    }

    // MARK: Scenery helpers

    /// A floor pixel in scene coordinates.
    private func point(_ x: Int, _ y: Int) -> CGPoint {
        CGPoint(x: (CGFloat(x) + 0.5) * px, y: (CGFloat(floorRows - y) - 0.5) * px)
    }

    /// Props stay off the clock, the unlock controls, the HUD, and each other.
    private func isClear(_ point: CGPoint, radius: CGFloat) -> Bool {
        let margin = px * 6 + radius
        guard point.x > margin, point.x < size.width - margin, point.y > px * 6, point.y < size.height - margin else { return false }
        if hasClock {
            let clock = CGRect(
                x: clockCenter.x - clockSize.width * 0.75, y: clockCenter.y - clockSize.height * 1.1,
                width: clockSize.width * 1.5, height: clockSize.height * 2.6)
            let controls = CGRect(x: size.width / 2 - size.height * 0.22, y: 0, width: size.height * 0.44, height: size.height * 0.3)
            if clock.insetBy(dx: -radius, dy: -radius).contains(point) || controls.insetBy(dx: -radius, dy: -radius).contains(point) {
                return false
            }
        }
        if point.y < px * 24, point.x < size.width * 0.24 || point.x > size.width * 0.6 { return false }
        return !obstacles.contains { $0.center.distance(to: point) < $0.radius + radius + px * 4 }
    }

    private func clearPoint(radius: CGFloat, _ random: inout SeededRandom) -> CGPoint? {
        for _ in 0..<40 {
            let point = CGPoint(x: .random(in: 0...size.width, using: &random), y: .random(in: 0...size.height, using: &random))
            if isClear(point, radius: radius) { return point }
        }
        return nil
    }

    /// A prop stands on its base point and sorts with the actors by height on screen.
    @discardableResult
    private func addProp(_ texture: SKTexture, at point: CGPoint, solid radius: CGFloat? = nil) -> SKSpriteNode {
        let prop = SKSpriteNode(texture: texture, size: CGSize(width: texture.size().width * px, height: texture.size().height * px))
        prop.anchorPoint = CGPoint(x: 0.5, y: 0)
        prop.position = point
        prop.zPosition = 10 + (1 - point.y / size.height)
        scenery.addChild(prop)
        if let radius { obstacles.append((point + CGVector(dx: 0, dy: radius * 0.5), radius)) }
        return prop
    }

    /// Actors walk around solid props.
    func avoidingObstacles(_ point: CGPoint, radius: CGFloat) -> CGPoint {
        var point = point
        for obstacle in obstacles {
            let offset = point - obstacle.center
            let reach = obstacle.radius + radius
            if offset.length < reach, offset.length > 0.01 {
                point = point + offset.unit * (reach - offset.length)
            }
        }
        return point
    }

    private func ambientGlow(_ color: UInt32, at point: CGPoint, size: CGFloat, alpha: CGFloat, pulse: TimeInterval? = nil) {
        let glow = SKSpriteNode(texture: Pixels.glow, size: CGSize(width: size, height: size))
        glow.color = SKColor(rgb: color)
        glow.colorBlendFactor = 1
        glow.blendMode = .add
        glow.alpha = alpha
        glow.position = point
        glow.zPosition = 0.6
        if let pulse {
            glow.run(.repeatForever(.sequence([
                .fadeAlpha(to: alpha * 0.45, duration: pulse),
                .fadeAlpha(to: alpha, duration: pulse),
            ])))
        }
        scenery.addChild(glow)
    }

    /// Small pieces that drift across the screen and wrap around, such as rain and embers.
    private func drift(count: Int, color: UInt32, size: CGSize, alpha: CGFloat, by vector: CGVector, duration: ClosedRange<Double>, additive: Bool, _ random: inout SeededRandom) {
        for _ in 0..<count {
            let piece = SKSpriteNode(color: SKColor(rgb: color), size: size)
            piece.alpha = alpha * .random(in: 0.4...1, using: &random)
            piece.blendMode = additive ? .add : .alpha
            piece.zPosition = 45
            let start = CGPoint(
                x: .random(in: 0...self.size.width, using: &random) - vector.dx / 2,
                y: .random(in: 0...self.size.height, using: &random) - vector.dy / 2)
            piece.position = start
            let move = SKAction.sequence([
                .move(by: vector, duration: .random(in: duration, using: &random)),
                .move(to: start, duration: 0),
            ])
            // Start each piece at a different point of its loop.
            piece.run(.sequence([.wait(forDuration: .random(in: 0...duration.upperBound, using: &random)), .repeatForever(move)]))
            scenery.addChild(piece)
        }
    }

    // MARK: Sceneries

    private func buildServerRoom(_ floor: inout PixelCanvas, _ random: inout SeededRandom) {
        // Raised floor tiles, some lighter.
        for y in 0..<floor.height {
            for x in 0..<floor.width {
                if x % 12 == 0 || y % 12 == 0 {
                    floor.set(x, y, 0x4A586C, alpha: 0.22)
                } else if levelHash(x / 12, y / 12, level.seed) > 0.8 {
                    floor.set(x, y, 0x33405A, alpha: 0.2)
                }
            }
        }
        // Cable runs.
        for _ in 0..<Int.random(in: 6...10, using: &random) {
            var x = Int.random(in: 0..<floor.width, using: &random)
            var y = Int.random(in: 0..<floor.height, using: &random)
            let color: UInt32 = [0xFF5C5C, 0xFFD23F, 0x4DA3FF, 0x3DDC84].randomElement(using: &random)!
            for segment in 0..<Int.random(in: 3...6, using: &random) {
                let length = Int.random(in: 10...70, using: &random) * (Bool.random(using: &random) ? 1 : -1)
                let end = segment % 2 == 0 ? (x + length, y) : (x, y + length)
                floor.line(x, y, end.0, end.1, color, alpha: 0.38)
                (x, y) = end
            }
        }
        // Racks with lights that blink.
        for _ in 0..<Int.random(in: 8...14, using: &random) {
            guard let spot = clearPoint(radius: px * 8, &random) else { continue }
            let lights = UInt64.random(in: 0...UInt64.max, using: &random)
            let frames = [rack(lights: lights, phase: 0), rack(lights: lights, phase: 1)]
            let prop = addProp(frames[0], at: spot, solid: px * 6)
            prop.run(.repeatForever(.animate(with: frames, timePerFrame: .random(in: 0.35...0.9, using: &random))))
            ambientGlow(0x2F6BFF, at: spot, size: px * 34, alpha: 0.12)
        }
    }

    private func rack(lights: UInt64, phase: Int) -> SKTexture {
        var canvas = PixelCanvas(width: 11, height: 17)
        canvas.fill(x: 0, y: 0, width: 11, height: 17, Pixels.ink)
        canvas.fill(x: 1, y: 1, width: 9, height: 15, 0x272C36)
        canvas.fill(x: 1, y: 1, width: 9, height: 1, 0x49525F)
        for row in 0..<6 {
            let y = 3 + row * 2
            canvas.fill(x: 2, y: y, width: 7, height: 1, 0x161A20)
            let state = levelHash(row, phase, lights)
            canvas.set(2, y, state > 0.45 ? 0x3DDC84 : state > 0.25 ? 0xFFB347 : 0x2A3038)
            if levelHash(row, 7, lights) > 0.6 { canvas.set(4, y, 0x4DA3FF) }
        }
        return canvas.texture()
    }

    private func buildCircuitBoard(_ floor: inout PixelCanvas, _ random: inout SeededRandom) {
        for y in 0..<floor.height {
            for x in 0..<floor.width {
                floor.set(x, y, 0x0F4A33, alpha: 0.2 + 0.14 * levelNoise(Double(x) / 40, Double(y) / 40, level.seed))
            }
        }
        // Traces end in a gold via.
        var paths: [[CGPoint]] = []
        for _ in 0..<Int.random(in: 40...70, using: &random) {
            var x = Int.random(in: 0..<floor.width, using: &random)
            var y = Int.random(in: 0..<floor.height, using: &random)
            var path = [point(x, y)]
            let startsHorizontal = Bool.random(using: &random)
            for segment in 0..<Int.random(in: 2...5, using: &random) {
                let length = Int.random(in: 8...50, using: &random) * (Bool.random(using: &random) ? 1 : -1)
                let end = (segment % 2 == 0) == startsHorizontal ? (x + length, y) : (x, y + length)
                floor.line(x, y, end.0, end.1, 0x35D08A, alpha: 0.55)
                (x, y) = end
                path.append(point(x, y))
            }
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 { floor.set(x + dx, y + dy, 0xE0B04A, alpha: 0.8) }
            }
            paths.append(path)
        }
        // Chips.
        let names = ["cpu", "gpu", "ram", "rom", "555", "npu", "ssd", "fpga"]
        for _ in 0..<Int.random(in: 6...10, using: &random) {
            guard let spot = clearPoint(radius: px * 12, &random) else { continue }
            let width = Int.random(in: 14...24, using: &random)
            let height = Int.random(in: 9...14, using: &random)
            var canvas = PixelCanvas(width: width, height: height + 2)
            canvas.fill(x: 0, y: 1, width: width, height: height, 0x14161A)
            canvas.fill(x: 1, y: 2, width: width - 2, height: 1, 0x2A2E36)
            for pin in stride(from: 1, to: width - 1, by: 2) {
                canvas.set(pin, 0, 0xC2C7D4)
                canvas.set(pin, height + 1, 0xC2C7D4)
            }
            let chip = addProp(canvas.texture(), at: spot, solid: px * CGFloat(width) * 0.4)
            let name = label(names.randomElement(using: &random)!, color: 0x8D94A6, scale: textScale)
            name.position = CGPoint(x: 0, y: chip.size.height / 2)
            name.zPosition = 0.01
            chip.addChild(name)
        }
        // Electrons run along some traces.
        for path in paths.shuffled(using: &random).prefix(18) {
            let electron = SKSpriteNode(color: SKColor(rgb: 0xC8FFE0), size: CGSize(width: px * 1.2, height: px * 1.2))
            electron.blendMode = .add
            electron.position = path[0]
            electron.zPosition = 0.7
            var steps: [SKAction] = []
            for (from, to) in zip(path, path.dropFirst()) {
                steps.append(.move(to: to, duration: Double(from.distance(to: to) / (px * 45)) + 0.01))
            }
            steps.append(.move(to: path[0], duration: 0))
            electron.run(.repeatForever(.sequence(steps)))
            scenery.addChild(electron)
        }
    }

    private func buildDeepSpace(_ floor: inout PixelCanvas, _ random: inout SeededRandom) {
        for _ in 0..<(floor.width * floor.height / 260) {
            let color: UInt32 = [0xFFFFFF, 0xFFFFFF, 0xBFD8FF, 0xFFE9B0].randomElement(using: &random)!
            floor.set(.random(in: 0..<floor.width, using: &random), .random(in: 0..<floor.height, using: &random), color, alpha: .random(in: 0.2...0.9, using: &random))
        }
        for color in [0x6B3FA0, 0x2B4C9B, 0x1E7A78, 0x9B2B6B] as [UInt32] {
            let spot = CGPoint(x: .random(in: 0...size.width, using: &random), y: .random(in: 0...size.height, using: &random))
            ambientGlow(color, at: spot, size: size.height * .random(in: 0.6...1.1, using: &random), alpha: 0.2)
        }
        // One planet with bands, lit from the left.
        let radius = Int.random(in: 16...26, using: &random)
        if let spot = clearPoint(radius: px * CGFloat(radius), &random) {
            let bands: [UInt32] = [[0xD98E5A, 0xB86B45, 0xE8B88A], [0x5A8ED9, 0x3F6BB0, 0x9CC2F2], [0x8AD98E, 0x4FA36B, 0xC8F2B8]].randomElement(using: &random)!
            var canvas = PixelCanvas(width: radius * 2 + 1, height: radius * 2 + 1)
            let seed = level.seed
            for y in -radius...radius {
                for x in -radius...radius where x * x + y * y <= radius * radius {
                    let band = Int((Double(y) / 4 + levelNoise(Double(x) / 9, Double(y) / 5, seed) * 2).rounded(.down))
                    let isDark = x > radius / 3 && (x > radius * 2 / 3 || (x + y) % 2 == 0)
                    canvas.set(x + radius, y + radius, bands[abs(band) % 3], alpha: isDark ? 0.45 : 1)
                }
            }
            addProp(canvas.texture(), at: spot, solid: px * CGFloat(radius) * 0.9)
        }
        // Asteroids bob slowly.
        for _ in 0..<Int.random(in: 6...10, using: &random) {
            let radius = Double.random(in: 4...9, using: &random)
            guard let spot = clearPoint(radius: px * CGFloat(radius), &random) else { continue }
            let rock = addProp(boulder(radius: radius, light: 0x9A8F86, dark: 0x5C544E, seed: random.next()), at: spot, solid: px * CGFloat(radius) * 0.8)
            let lift = px * .random(in: 1...3, using: &random)
            let time = Double.random(in: 2...4, using: &random)
            rock.run(.repeatForever(.sequence([.moveBy(x: 0, y: lift, duration: time).eased(.easeInEaseOut), .moveBy(x: 0, y: -lift, duration: time).eased(.easeInEaseOut)])))
        }
        // A shooting star now and then.
        scenery.run(.repeatForever(.sequence([
            .wait(forDuration: 7, withRange: 8),
            .run { [unowned self] in
                let star = SKSpriteNode(color: .white, size: CGSize(width: px * 8, height: px * 0.7))
                star.blendMode = .add
                star.zRotation = -.pi / 5
                star.position = CGPoint(x: .random(in: 0...size.width), y: size.height * .random(in: 0.5...1))
                star.zPosition = 0.8
                star.run(.sequence([
                    .group([.move(by: CGVector(angle: -.pi / 5) * (size.height * 0.7), duration: 0.5), .fadeOut(withDuration: 0.5)]),
                    .removeFromParent(),
                ]))
                scenery.addChild(star)
            },
        ])))
    }

    private func boulder(radius: Double, light: UInt32, dark: UInt32, seed: UInt64) -> SKTexture {
        let side = Int(radius * 2.8) + 3
        var canvas = PixelCanvas(width: side, height: side)
        // An ink blob one pixel larger makes the outline.
        canvas.blob(centerX: side / 2, centerY: side / 2, radius: radius + 1, seed: seed) { _, _ in Pixels.ink }
        canvas.blob(centerX: side / 2, centerY: side / 2, radius: radius, seed: seed) { dx, dy in dx + dy > 0.35 ? dark : light }
        return canvas.texture()
    }

    private func buildNeonRooftop(_ floor: inout PixelCanvas, _ random: inout SeededRandom) {
        // Wet asphalt with puddles that reflect the signs.
        for y in 0..<floor.height {
            for x in 0..<floor.width {
                floor.set(x, y, 0x1C2438, alpha: 0.3 + 0.12 * levelNoise(Double(x) / 22, Double(y) / 22, level.seed))
                let puddle = levelNoise(Double(x) / 30, Double(y) / 18, level.seed &+ 1)
                if puddle > 0.74 {
                    let isPink = levelNoise(Double(x) / 50, Double(y) / 50, level.seed &+ 2) > 0.5
                    floor.set(x, y, isPink ? 0xB01E96 : 0x0A8FB8, alpha: puddle > 0.77 ? 0.2 : 0.32)
                }
            }
        }
        // Neon signs flicker.
        let words = ["open", "404", "sudo", "lgtm", "24h", "noodles", "deploy", "ramen", "null", "hotfix"]
        for _ in 0..<Int.random(in: 5...8, using: &random) {
            guard let spot = clearPoint(radius: px * 14, &random) else { continue }
            let color: UInt32 = [0xFF2BD6, 0x00F0FF, 0xFFD23F, 0x7CFF6B].randomElement(using: &random)!
            let word = label(words.randomElement(using: &random)!, color: color, scale: textScale * 2)
            var canvas = PixelCanvas(width: Int(word.size.width / px) + 6, height: Int(word.size.height / px) + 9)
            canvas.fill(x: 0, y: 0, width: canvas.width, height: canvas.height - 5, 0x10131C)
            canvas.fill(x: canvas.width / 2 - 1, y: canvas.height - 5, width: 2, height: 5, 0x3A4252)
            let sign = addProp(canvas.texture(), at: spot, solid: px * 4)
            word.position = CGPoint(x: 0, y: sign.size.height - (sign.size.height - px * 5) / 2)
            word.zPosition = 0.01
            sign.addChild(word)
            ambientGlow(color, at: spot + CGVector(dx: 0, dy: sign.size.height * 0.6), size: px * 46, alpha: 0.28, pulse: .random(in: 0.08...1.4, using: &random))
        }
        drift(count: 90, color: 0xA8CCFF, size: CGSize(width: px * 0.5, height: px * 4), alpha: 0.4,
              by: CGVector(dx: -size.height * 0.25, dy: -size.height * 1.1), duration: 0.55...0.95, additive: false, &random)
        // Lightning.
        scenery.run(.repeatForever(.sequence([
            .wait(forDuration: 18, withRange: 16),
            .run { [unowned self] in
                let flash = SKSpriteNode(color: .white, size: size)
                flash.anchorPoint = .zero
                flash.alpha = 0.16
                flash.zPosition = 46
                flash.run(.sequence([.fadeAlpha(to: 0.03, duration: 0.08), .fadeAlpha(to: 0.12, duration: 0.05), .fadeOut(withDuration: 0.3), .removeFromParent()]))
                scenery.addChild(flash)
                shake(1.5)
            },
        ])))
    }

    private func buildGarden(_ floor: inout PixelCanvas, _ random: inout SeededRandom) {
        // Grass in patches, thinner at the edges.
        for y in 0..<floor.height {
            for x in 0..<floor.width {
                let grass = levelNoise(Double(x) / 30, Double(y) / 30, level.seed) * 0.7 + levelNoise(Double(x) / 9, Double(y) / 9, level.seed &+ 1) * 0.3
                if grass > 0.62 || (grass > 0.45 && (x + y) % 2 == 0) {
                    floor.set(x, y, grass > 0.7 ? 0x4FA84A : 0x2F7A3A, alpha: 0.32)
                }
            }
        }
        // A dirt path wanders across.
        var pathY = Int.random(in: floor.height / 3...floor.height * 2 / 3, using: &random)
        for x in 0..<floor.width {
            pathY = min(max(pathY + Int.random(in: -1...1, using: &random), 8), floor.height - 8)
            floor.fill(x: x, y: pathY, width: 1, height: 6, 0x7A6240, alpha: 0.4)
        }
        for _ in 0..<(floor.width * floor.height / 900) {
            let x = Int.random(in: 0..<floor.width, using: &random)
            let y = Int.random(in: 0..<floor.height, using: &random)
            floor.set(x, y, [0xFF6B9A, 0xFFD23F, 0xFFFFFF, 0xB48CFF].randomElement(using: &random)!, alpha: 0.9)
            floor.set(x, y + 1, 0x3E8E41, alpha: 0.8)
        }
        // Trees: a trunk and a canopy of blobs.
        for _ in 0..<Int.random(in: 9...14, using: &random) {
            guard let spot = clearPoint(radius: px * 9, &random) else { continue }
            var canvas = PixelCanvas(width: 23, height: 26)
            canvas.fill(x: 10, y: 17, width: 3, height: 9, 0x5A3E28)
            canvas.fill(x: 9, y: 17, width: 1, height: 9, Pixels.ink)
            canvas.fill(x: 13, y: 17, width: 1, height: 9, Pixels.ink)
            let seed = random.next()
            canvas.blob(centerX: 11, centerY: 10, radius: 9, seed: seed) { _, _ in Pixels.ink }
            canvas.blob(centerX: 11, centerY: 10, radius: 8, seed: seed) { dx, dy in
                dx + dy > 0.4 ? 0x1F5B2E : dx + dy < -0.5 ? 0x6CC565 : 0x3B8F44
            }
            addProp(canvas.texture(), at: spot, solid: px * 3)
        }
        // Fireflies.
        for _ in 0..<28 {
            let fly = SKSpriteNode(texture: Pixels.glow, size: CGSize(width: px * 5, height: px * 5))
            fly.color = SKColor(rgb: 0xD8FF7A)
            fly.colorBlendFactor = 1
            fly.blendMode = .add
            fly.position = CGPoint(x: .random(in: 0...size.width, using: &random), y: .random(in: 0...size.height, using: &random))
            fly.zPosition = 44
            let wander = CGVector(angle: .random(in: 0...6.28, using: &random)) * (px * .random(in: 8...22, using: &random))
            let time = Double.random(in: 2...5, using: &random)
            fly.run(.repeatForever(.sequence([.move(by: wander, duration: time).eased(.easeInEaseOut), .move(by: wander * -1, duration: time).eased(.easeInEaseOut)])))
            fly.run(.repeatForever(.sequence([.fadeAlpha(to: 0.1, duration: time / 3), .fadeAlpha(to: 0.9, duration: time / 3)])))
            scenery.addChild(fly)
        }
    }

    private func buildLava(_ floor: inout PixelCanvas, _ random: inout SeededRandom) {
        // Dark rock, glowing cracks, and pools.
        var pools: [CGPoint] = []
        for y in 0..<floor.height {
            for x in 0..<floor.width {
                let rock = levelNoise(Double(x) / 20, Double(y) / 20, level.seed)
                floor.set(x, y, 0x2A1C1C, alpha: 0.32 + 0.12 * rock)
                let crack = abs(levelNoise(Double(x) / 34, Double(y) / 34, level.seed &+ 1) - 0.5)
                if crack < 0.012 {
                    floor.set(x, y, 0xFFC04A, alpha: 0.9)
                } else if crack < 0.03 {
                    floor.set(x, y, 0xE0431F, alpha: 0.55)
                }
                let pool = levelNoise(Double(x) / 48, Double(y) / 48, level.seed &+ 2)
                if pool > 0.8 {
                    floor.set(x, y, pool > 0.86 ? 0xFF8A2D : 0xC23A14, alpha: 0.45)
                    if pool > 0.86, x % 14 == 0, y % 14 == 0 { pools.append(point(x, y)) }
                }
            }
        }
        for spot in pools.prefix(10) {
            ambientGlow(0xFF5A1F, at: spot, size: px * 44, alpha: 0.14, pulse: .random(in: 0.8...1.8, using: &random))
        }
        for _ in 0..<Int.random(in: 8...13, using: &random) {
            let radius = Double.random(in: 4...8, using: &random)
            guard let spot = clearPoint(radius: px * CGFloat(radius), &random) else { continue }
            addProp(boulder(radius: radius, light: 0x5E4A48, dark: 0x2E2222, seed: random.next()), at: spot, solid: px * CGFloat(radius) * 0.8)
        }
        if let spot = clearPoint(radius: px * 16, &random) {
            let sign = label("this is fine", color: 0xFFD08A, scale: textScale * 1.5)
            sign.position = spot
            sign.zPosition = 3
            scenery.addChild(sign)
        }
        drift(count: 46, color: 0xFF9A3C, size: CGSize(width: px, height: px), alpha: 0.9,
              by: CGVector(dx: size.height * 0.08, dy: size.height * 0.7), duration: 3...7, additive: true, &random)
    }

    private func coffeeMachine() -> SKTexture {
        var canvas = PixelCanvas(width: 10, height: 13)
        canvas.fill(x: 0, y: 0, width: 10, height: 13, Pixels.ink)
        canvas.fill(x: 1, y: 1, width: 8, height: 11, 0x8D94A6)
        canvas.fill(x: 1, y: 1, width: 8, height: 3, 0x3A4252)
        canvas.set(7, 2, 0xFF4D4D)
        canvas.fill(x: 3, y: 6, width: 4, height: 4, 0x1A1D24)
        canvas.fill(x: 4, y: 8, width: 2, height: 2, 0xFFFFFF)
        return canvas.texture()
    }
}
