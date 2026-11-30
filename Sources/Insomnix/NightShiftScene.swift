import SpriteKit

/// "Night Shift": a self-playing bug hunt behind the lock screen. The heroes
/// are the agents that really run on this Mac. A kind with no process sleeps.
final class NightShiftScene: SKScene {
    /// The clock is on the primary screen only.
    var hasClock = true
    var onTick: () -> Void = {}
    /// Receives the floor of each new level. Without it, the scene draws the floor itself.
    var onFloor: ((CGImage) -> Void)?
    /// Offline rendering turns this off: no process sampling, no wall clock.
    var isLive = true

    /// When the sleep block went on. Nil while the Mac may sleep.
    static var awakeSince: Date?

    let world = SKNode()
    let hud = SKNode()
    var px: CGFloat = 4
    var textScale: CGFloat = 2
    var heroes: [Hero] = []
    var bugs: [Bug] = []
    var shots: [Shot] = []
    var time: TimeInterval = 0
    var heat = 0.5
    var load = 0.0
    var counts: [AgentID: Int] = [:]
    var bugsFixed = UserDefaults.standard.integer(forKey: "bugsFixed")
    var alarmUntil: TimeInterval = 0

    /// The level in play. A fixed `seed` makes offline renders repeatable.
    var seed: UInt64?
    var level = Level(seed: 0)
    var scenery = SKNode()
    var floorRows = 0
    var obstacles: [(center: CGPoint, radius: CGFloat)] = []
    var hazards: [(center: CGPoint, radius: CGFloat, until: TimeInterval)] = []
    var levelEndsAt = TimeInterval.infinity
    var eventIn: TimeInterval = 0
    var breakUntil: TimeInterval = 0
    var breakPoint = CGPoint.zero
    var teamScores = [0, 0]
    var teamNames = ("tabs", "spaces")
    var heroScale: CGFloat = 1
    var speedScale: CGFloat = 1
    var gravityScale: CGFloat = 1
    var bugScale: CGFloat = 1

    private var hasStarted = false
    private var lastUpdate: TimeInterval = 0
    private var hitStop: TimeInterval = 0
    private var shakeAmount: CGFloat = 0
    private var spawnIn: TimeInterval = 2
    private var duelIn: TimeInterval = 20
    private var chatterIn: TimeInterval = 5
    private var hudIn: TimeInterval = 0
    private var hudLines: [SKSpriteNode] = []
    private var motes: [SKSpriteNode] = []
    private var lastMinute = -1
    private var hasCharged = false
    private var savedBugsFixed = 0
    private var mouse = CGPoint.zero
    private var mouseStill: TimeInterval = 10
    private var typingReactIn: TimeInterval = 0

    static let workLines = [
        "refactoring...", "running tests...", "LGTM", "ship it", "git push --force",
        "works on my machine", "TODO: fix later", "compacting context...", "npm install...",
        "one more fix", "rewriting in rust", "reading docs (lol)", "it compiles!",
        "who wrote this?", "it was me", "adding more logs", "just a small pr",
    ]
    static let hurtLines = ["ouch", "segfault!", "429", "panic!", "context lost", "stack overflow", "hey!"]
    static let intruderLines = [
        "wrong!", "nice try", "intruder!!", "lol", "calling security", "who are you?",
        "not the boss", "access denied", "try 1234 (jk)",
    ]

    // MARK: Layout

    var clockCenter: CGPoint {
        CGPoint(x: size.width / 2, y: size.height * (hasClock ? 0.822 : 0.5))
    }

    var clockSize: CGSize {
        CGSize(width: size.height * 0.31, height: size.height * 0.1)
    }

    var fieldPoint: CGPoint {
        CGPoint(x: size.width / 2, y: size.height * 0.115)
    }

    /// A range can never be empty here, even if the scene shrinks: an empty range would crash the lock.
    func randomPoint(margin: CGFloat? = nil) -> CGPoint {
        let margin = margin ?? px * 10
        return CGPoint(
            x: .random(in: margin...max(margin, size.width - margin)),
            y: .random(in: margin...max(margin, size.height - margin)))
    }

    func clamped(_ point: CGPoint) -> CGPoint {
        let margin = px * 6
        return CGPoint(
            x: min(max(point.x, margin), size.width - margin),
            y: min(max(point.y, margin), size.height - margin))
    }

    func isAwake(_ hero: Hero) -> Bool {
        hero.hasProcess || time < hero.awakeUntil || bugs.contains { $0.kind == .boss }
    }

    // MARK: Loop

    override func sceneDidLoad() {
        scaleMode = .resizeFill
        backgroundColor = .clear
    }

    override func update(_ currentTime: TimeInterval) {
        // The scene gets its real size after the view lays out.
        guard size.width > 100, size.height > 100 else { return }
        if !hasStarted {
            hasStarted = true
            start()
        }
        let dt = lastUpdate == 0 ? 1.0 / 60 : min(currentTime - lastUpdate, 1.0 / 20)
        lastUpdate = currentTime

        // The shake decays even while a hit stop holds the world.
        shakeAmount *= CGFloat(pow(0.0008, dt))
        world.position = shakeAmount > 0.5
            ? CGPoint(x: .random(in: -shakeAmount...shakeAmount), y: .random(in: -shakeAmount...shakeAmount))
            : .zero
        if hitStop > 0 {
            hitStop -= dt
            return
        }

        time += dt
        direct(dt)
        for hero in heroes { update(hero, dt) }
        for bug in bugs { update(bug, dt) }
        updateShots(dt)
        bugs.removeAll { $0.isDead }
        for mote in motes {
            mote.position.x -= px * 2 * CGFloat(dt) * mote.xScale
            mote.position.y += px * 1.2 * CGFloat(dt) * mote.xScale
            if mote.position.x < 0 { mote.position.x += size.width }
            if mote.position.y > size.height { mote.position.y -= size.height }
        }
        updateHUD(dt)
    }

    private func start() {
        px = max(3, (size.height / 200).rounded())
        textScale = max(2, (px / 2).rounded(.down))
        addChild(world)
        hud.zPosition = 1000
        addChild(hud)

        for _ in 0..<60 {
            let mote = SKSpriteNode(color: .white, size: CGSize(width: px * 0.5, height: px * 0.5))
            mote.position = CGPoint(x: .random(in: 0...size.width), y: .random(in: 0...size.height))
            mote.alpha = .random(in: 0.04...0.2)
            mote.setScale(.random(in: 0.6...2))
            world.addChild(mote)
            motes.append(mote)
        }
        // Test aid: `--seed N` fixes the first level of a live lock.
        let arguments = CommandLine.arguments
        let forced = arguments.firstIndex(of: "--seed").flatMap { arguments.dropFirst($0 + 1).first }.flatMap { UInt64($0) }
        beginLevel(seed: seed ?? forced ?? .random(in: 0...UInt64.max))
        for (index, id) in AgentID.allCases.enumerated() {
            deploy(id, after: 0.25 + Double(index) * 0.12)
        }
        for index in 0..<5 {
            let line = SKSpriteNode()
            line.alpha = 0.5
            line.anchorPoint = CGPoint(x: index < 2 ? 0 : 1, y: 0)
            hud.addChild(line)
            hudLines.append(line)
        }
        savedBugsFixed = bugsFixed
        if isLive { sampleRoster() }
    }

    /// Heroes drop in from above and land with a squash.
    func deploy(_ id: AgentID, after delay: TimeInterval = 0) {
        let hero = Hero(id: id, px: px, textScale: textScale)
        let margin = size.width * 0.07
        hero.home = [
            CGPoint(x: margin, y: size.height * 0.22), CGPoint(x: size.width - margin, y: size.height * 0.22),
            CGPoint(x: margin, y: size.height * 0.45), CGPoint(x: size.width - margin, y: size.height * 0.45),
            CGPoint(x: margin, y: size.height * 0.68),
        ][id.rawValue] + CGVector(dx: .random(in: -px * 6...px * 6), dy: .random(in: -px * 6...px * 6))
        hero.node.position = randomPoint()
        hero.goal = randomPoint()
        hero.height = px * 150
        hero.dropIn = delay
        hero.node.alpha = 0
        hero.node.run(.sequence([.wait(forDuration: delay), .fadeIn(withDuration: 0.05)]))
        if id == .pi {
            for digit in "31415926" {
                let texture = Pixels.text(String(digit))
                let sprite = SKSpriteNode(texture: texture, size: CGSize(width: texture.size().width * textScale, height: texture.size().height * textScale))
                sprite.color = SKColor(rgb: 0xE2D4FF)
                sprite.colorBlendFactor = 1
                hero.node.addChild(sprite)
                hero.halo.append(sprite)
                hero.haloReady.append(0)
            }
        }
        world.addChild(hero.node)
        heroes.append(hero)
    }

    func shake(_ amount: CGFloat) {
        shakeAmount = max(shakeAmount, amount * px * 0.5)
    }

    /// A hit stop: heroes, bugs, and shots hold still for a few frames on a
    /// heavy hit. Sparks keep flying. The stop must not touch `world.speed`:
    /// a speed change from inside an action block makes that block run again.
    func freeze(_ seconds: TimeInterval) {
        hitStop = max(hitStop, seconds)
    }

    // MARK: Director

    private func direct(_ dt: TimeInterval) {
        // The situation of the level sets how often bugs come.
        let rate = level.situation.spawnRate
        spawnIn -= dt
        if spawnIn <= 0, time >= breakUntil, bugs.count < Int((8 + 30 * heat) * rate.squareRoot()) {
            spawnIn = (3.2 - 2.75 * heat) * .random(in: 0.6...1.4) / rate
            if Int.random(in: 0..<100) < (level.situation == .fridayDeploy ? 35 : 20) {
                openPortal(.glitch, at: edgePoint())
            } else {
                openPortal(.beetle, at: edgePoint(), count: .random(in: 1...3))
            }
        }
        directSituation(dt)
        if time >= levelEndsAt { nextLevel() }

        // With nothing to hunt, two heroes settle an old argument.
        duelIn -= dt
        let awake = heroes.filter { isAwake($0) && $0.stun <= 0 }
        if duelIn <= 0, bugs.count < 3, awake.count >= 2, level.situation != .civilWar, time >= breakUntil {
            duelIn = .random(in: 22...40)
            let pair = awake.shuffled().prefix(2)
            let topic = [("tabs!", "spaces!"), ("vim!", "emacs!"), ("rebase!", "merge!"), ("rust!", "go!")].randomElement()!
            pair.first!.foe = pair.last!
            pair.last!.foe = pair.first!
            for hero in pair { hero.foeUntil = time + 3 }
            say(pair.first!, topic.0)
            say(pair.last!, topic.1)
        }

        // One hero at a time talks about the work.
        chatterIn -= dt
        if chatterIn <= 0, let hero = awake.randomElement() {
            chatterIn = .random(in: 4...9)
            say(hero, (Bool.random() ? hero.art.lines : Self.workLines).randomElement()!)
        }

        typingReactIn -= dt
        if isLive, let view, let window = view.window {
            let point = convertPoint(fromView: view.convert(window.mouseLocationOutsideOfEventStream, from: nil))
            if point.distance(to: mouse) > px * 2 {
                if mouseStill > 4 { someoneMovedTheMouse(to: point) }
                mouseStill = 0
            } else {
                mouseStill += dt
            }
            mouse = point
            // The cursor hero thinks the real pointer is family.
            if mouseStill < 1.5, let cursor = heroes.first(where: { $0.id == .cursor && $0.stun <= 0 }) {
                cursor.awakeUntil = max(cursor.awakeUntil, time + 3)
                cursor.mode = .rally(point, until: time + 1)
            }
        }
    }

    private func edgePoint() -> CGPoint {
        let inside = randomPoint(margin: px * 8)
        switch Int.random(in: 0..<4) {
        case 0: return CGPoint(x: px * 8, y: inside.y)
        case 1: return CGPoint(x: size.width - px * 8, y: inside.y)
        case 2: return CGPoint(x: inside.x, y: px * 8)
        default: return CGPoint(x: inside.x, y: size.height - px * 8)
        }
    }

    /// A tear opens in the screen and a bug climbs out.
    func openPortal(_ kind: BugKind, at point: CGPoint, count: Int = 1) {
        let tear = SKNode()
        tear.position = point
        tear.zPosition = 30
        for index in 0..<9 {
            let bit = SKSpriteNode(
                color: SKColor(rgb: index % 2 == 0 ? 0x00F0FF : 0xFF2BD6),
                size: CGSize(width: px * .random(in: 1...4), height: px))
            bit.position = CGPoint(x: .random(in: -px...px), y: (CGFloat(index) - 4) * px)
            bit.blendMode = .add
            bit.run(.repeatForever(.sequence([
                .moveBy(x: px * 2, y: 0, duration: 0.04),
                .moveBy(x: -px * 2, y: 0, duration: 0.04),
            ])))
            tear.addChild(bit)
        }
        tear.yScale = 0.1
        tear.run(.sequence([
            .scaleY(to: 1, duration: 0.12),
            .wait(forDuration: 0.35),
            .repeat(.sequence([
                .run { [unowned self] in spawn(kind, at: point) },
                .wait(forDuration: 0.14),
            ]), count: count),
            .scaleY(to: 0, duration: 0.1),
            .removeFromParent(),
        ]))
        world.addChild(tear)
        glow(at: point, color: 0xFF2BD6, size: px * 18, life: 0.6)
    }

    @discardableResult
    func spawn(_ kind: BugKind, at point: CGPoint) -> Bug {
        let bug = Bug(kind: kind, px: px, scale: bugScale)
        bug.node.position = point
        bug.seeksClock = hasClock && kind == .beetle && (level.situation == .defendTheClock || Int.random(in: 0..<100) < 55)
        if kind == .boss {
            let bar = SKSpriteNode(color: SKColor(rgb: 0xFFD23F), size: CGSize(width: bug.sprite.size.width, height: px))
            bar.anchorPoint = CGPoint(x: 0, y: 0.5)
            bar.position = CGPoint(x: -bug.sprite.size.width / 2, y: bug.sprite.size.height / 2 + px * 3)
            bug.node.addChild(bar)
            bug.bar = bar
        }
        bug.sprite.setScale(0.2)
        bug.sprite.run(.sequence([.scale(to: 1.2, duration: 0.1), .scale(to: 1, duration: 0.08)]))
        world.addChild(bug.node)
        bugs.append(bug)
        return bug
    }

    // MARK: Events

    /// A ring pulls in toward the clock one second before the minute changes.
    func chargeTick() {
        let center = clockCenter
        for index in 0..<48 {
            let angle = CGFloat(index) / 48 * 2 * .pi
            let bit = SKSpriteNode(color: SKColor(rgb: 0xCFEFFF), size: CGSize(width: px, height: px))
            bit.position = center + CGVector(angle: angle) * (size.height * 0.4)
            bit.alpha = 0
            bit.zPosition = 30
            bit.blendMode = .add
            bit.run(.sequence([
                .group([.move(to: center, duration: 0.9).eased(.easeIn), .fadeAlpha(to: 0.9, duration: 0.9)]),
                .removeFromParent(),
            ]))
            world.addChild(bit)
        }
    }

    /// The clock detonates. The wave fries bugs, and each hero hops as it passes.
    func tick() {
        onTick()
        let center = clockCenter
        let reach = size.height * 0.6
        for index in 0..<90 {
            let angle = CGFloat(index) / 90 * 2 * .pi
            let bit = SKSpriteNode(color: SKColor(rgb: 0xCFEFFF), size: CGSize(width: px * 1.5, height: px * 1.5))
            bit.position = center
            bit.zPosition = 30
            bit.blendMode = .add
            bit.run(.sequence([
                .group([
                    .move(by: CGVector(angle: angle) * reach, duration: 0.75).eased(),
                    .sequence([.wait(forDuration: 0.45), .fadeOut(withDuration: 0.3)]),
                ]),
                .removeFromParent(),
            ]))
            world.addChild(bit)
        }
        glow(at: center, color: 0xBFE8FF, size: reach, life: 0.6)
        shake(5)
        for bug in bugs where bug.kind != .boss {
            let offset = bug.node.position - center
            guard offset.length < reach else { continue }
            bug.node.run(.sequence([
                .wait(forDuration: Double(offset.length / reach) * 0.5),
                .run { [unowned self] in damage(bug, 99, from: offset.unit) },
            ]))
        }
        for hero in heroes {
            let distance = hero.node.position.distance(to: center)
            hero.node.run(.sequence([
                .wait(forDuration: Double(distance / reach) * 0.5),
                .run { [unowned self] in hop(hero) },
            ]))
        }
    }

    func summonBoss() {
        guard !bugs.contains(where: { $0.kind == .boss }) else { return }
        let point = CGPoint(x: Bool.random() ? px * 30 : size.width - px * 30, y: size.height * 0.5)
        openPortal(.boss, at: point)
        banner("merge conflict!", color: 0xFFD23F)
        shake(6)
        for hero in heroes where !hero.hasProcess { say(hero, "!") }
    }

    /// A wrong password. Everybody wakes up and surrounds the password field.
    func intruderAlert() {
        alarmUntil = time + 4.5
        banner("intruder alert", color: 0xFF4D4D)
        shake(5)
        for side in [0, size.width] {
            let siren = SKSpriteNode(texture: Pixels.glow, size: CGSize(width: size.height * 0.9, height: size.height * 0.9))
            siren.color = SKColor(rgb: 0xFF2A2A)
            siren.colorBlendFactor = 1
            siren.blendMode = .add
            siren.alpha = 0
            siren.position = CGPoint(x: side, y: size.height / 2)
            siren.zPosition = 5
            siren.run(.sequence([
                .repeat(.sequence([.fadeAlpha(to: 0.55, duration: 0.25), .fadeAlpha(to: 0.1, duration: 0.3)]), count: 8),
                .fadeOut(withDuration: 0.2),
                .removeFromParent(),
            ]))
            world.addChild(siren)
        }
        for (index, hero) in heroes.enumerated() {
            hero.awakeUntil = time + 6
            hero.stun = 0
            hero.body.zRotation = 0
            hero.mode = .rally(fieldPoint, until: alarmUntil)
            hero.node.run(.sequence([
                .wait(forDuration: 0.3 + Double(index) * 0.25),
                .run { [unowned self] in say(hero, Self.intruderLines.randomElement()!) },
            ]))
        }
    }

    func someoneIsTyping() {
        guard typingReactIn <= 0, time > alarmUntil else { return }
        typingReactIn = 7
        let lines = ["shh...", "is that the boss?", "*not looking*", "typing...", "password time"]
        for hero in heroes.filter({ isAwake($0) }).shuffled().prefix(3) {
            hero.facing = fieldPoint.x < hero.node.position.x ? -1 : 1
            hero.mode = .busy(until: time + 0.9)
            say(hero, lines.randomElement()!)
        }
    }

    private func someoneMovedTheMouse(to point: CGPoint) {
        guard time > alarmUntil else { return }
        let nearest = heroes.filter { isAwake($0) }.min {
            $0.node.position.distance(to: point) < $1.node.position.distance(to: point)
        }
        if let nearest { say(nearest, ["who's there?", "hands off", "we're working", "boss?"].randomElement()!) }
        if let cursor = heroes.first(where: { $0.id == .cursor }) { say(cursor, "cousin!!") }
    }

    func welcomeBack() {
        for hero in heroes {
            hop(hero)
            say(hero, ["welcome back!", "boss!", "all done!", "hi boss"].randomElement()!)
        }
        for _ in 0..<40 {
            let color: UInt32 = [0xFF8A4C, 0x3DDC84, 0xB48CFF, 0xFFFFFF, 0xFFD23F].randomElement()!
            let bit = SKSpriteNode(color: SKColor(rgb: color), size: CGSize(width: px * 1.5, height: px * 1.5))
            bit.position = fieldPoint
            bit.zPosition = 40
            bit.run(.move(by: CGVector(angle: .random(in: 0.3...2.8)) * (px * .random(in: 30...110)), duration: 0.5).eased())
            world.addChild(bit)
        }
    }

    // MARK: Real agents

    private func sampleRoster() {
        Task { [weak self] in
            while !Task.isCancelled {
                let sample = await Roster.sample()
                guard let self else { return }
                let counts = AgentID.allCases.map { ($0, sample.counts[$0.rawValue]) }
                apply(counts: Dictionary(uniqueKeysWithValues: counts), load: sample.load)
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    /// A kind with a process is on duty. Up to four heroes show per kind.
    func apply(counts: [AgentID: Int], load: Double) {
        guard hasStarted else { return }
        self.counts = counts
        self.load = load
        heat += (min(max(load / 10, 0.3), 1) - heat) * 0.5
        for id in AgentID.allCases {
            let running = counts[id, default: 0]
            let mine = heroes.filter { $0.id == id }
            for hero in mine where hero.hasProcess != (running > 0) {
                hero.hasProcess = running > 0
                say(hero, running > 0 ? "on duty!" : "off duty... zzz")
            }
            let wanted = min(max(running, 1), 4)
            if mine.count < wanted {
                for _ in mine.count..<wanted { deploy(id, after: .random(in: 0...0.6)) }
            }
        }
    }

    // MARK: HUD

    private func updateHUD(_ dt: TimeInterval) {
        hudIn -= dt
        guard hudIn <= 0 else { return }
        hudIn = 0.5

        if isLive {
            let now = Calendar.current.dateComponents([.minute, .second], from: Date())
            if now.second == 59, !hasCharged {
                hasCharged = true
                chargeTick()
            }
            if let minute = now.minute, minute != lastMinute {
                if lastMinute >= 0 {
                    tick()
                    if minute % 5 == 0 { summonBoss() }
                }
                lastMinute = minute
                hasCharged = false
            }
            if bugsFixed - savedBugsFixed >= 10 {
                UserDefaults.standard.set(bugsFixed, forKey: "bugsFixed")
                savedBugsFixed = bugsFixed
            }
        }

        var awakeLine = "sleep allowed"
        if let since = Self.awakeSince {
            let awake = Int(Date().timeIntervalSince(since))
            awakeLine = String(format: "awake %02d:%02d:%02d", awake / 3600, awake / 60 % 60, awake % 60)
        }
        let roster = AgentID.allCases.map { "\($0.art.name) x\(counts[$0, default: 0])" }.joined(separator: "  ")
        var headline = "\(level.biome.title) / \(level.situation.title)"
        if level.situation == .civilWar {
            headline = "\(teamNames.0) \(teamScores[0]) : \(teamScores[1]) \(teamNames.1)"
        }
        let texts = [
            headline,
            "bugs fixed \(String(format: "%06d", bugsFixed))",
            awakeLine,
            roster,
            "load \(Int(load))%",
        ]
        let inset = px * 6
        let lineHeight = textScale * 8
        let rows: [CGFloat] = [1, 0, 2, 1, 0]
        for (index, text) in texts.enumerated() {
            let texture = Pixels.text(text)
            let line = hudLines[index]
            line.texture = texture
            line.size = CGSize(width: texture.size().width * textScale, height: texture.size().height * textScale)
            line.position = CGPoint(x: index < 2 ? inset : size.width - inset, y: inset + rows[index] * lineHeight)
        }
    }
}
