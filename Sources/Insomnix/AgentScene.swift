import SpriteKit

/// Pixel agents that run around the lock screen, shoot each other, and talk
/// about the work they do while the Mac stays awake.
final class AgentScene: SKScene {
    private var agents: [Agent] = []
    private var pixel: CGFloat = 4

    private static let workLines = [
        "refactoring…", "running tests…", "LGTM", "ship it", "git push --force",
        "works on my machine", "TODO: fix later", "compacting context…", "npm install…",
        "one more fix", "rewriting in Rust", "reading docs (lol)", "it compiles!",
    ]
    private static let hitLines = [
        "ouch", "segfault!", "429", "merge conflict!", "panic!", "context lost",
        "undefined is not a function", "stack overflow",
    ]

    override func sceneDidLoad() {
        scaleMode = .resizeFill
        backgroundColor = .clear
    }

    override func update(_ currentTime: TimeInterval) {
        // The scene gets its real size after the view lays out.
        if agents.isEmpty, size.width > 100 { start() }

        for case let bullet as Bullet in children {
            let target = agents.enumerated().first { index, agent in
                index != bullet.shooter
                    && hypot(agent.node.position.x - bullet.position.x, agent.node.position.y - bullet.position.y) < pixel * 6
            }
            if let target {
                hit(target.element, direction: bullet.direction)
                bullet.removeFromParent()
            }
        }
    }

    private func start() {
        pixel = max(3, (size.height / 240).rounded())
        let count = max(AgentKind.all.count, Int(size.width * size.height / 500_000))
        for index in 0..<count {
            let agent = Agent(kind: AgentKind.all[index % AgentKind.all.count], pixel: pixel)
            agent.node.position = randomPoint()
            addChild(agent.node)
            agents.append(agent)
            wander(agent)
            agent.node.run(.repeatForever(.sequence([
                .wait(forDuration: 9, withRange: 10),
                .run { [unowned self, unowned agent] in say(Self.workLines.randomElement()!, agent) },
            ])))
        }
        run(.repeatForever(.sequence([
            .wait(forDuration: 0.9, withRange: 1),
            .run { [unowned self] in fire() },
        ])))
    }

    private func randomPoint() -> CGPoint {
        let margin = pixel * 10
        return CGPoint(
            x: .random(in: margin...(size.width - margin)),
            y: .random(in: margin...(size.height - margin)))
    }

    private func wander(_ agent: Agent) {
        let target = randomPoint()
        let from = agent.node.position
        let hasZoomies = Int.random(in: 0..<8) == 0
        let speed = (hasZoomies ? 190 : CGFloat.random(in: 30...65)) * pixel
        if hasZoomies { say("ship it!!", agent) }
        agent.sprite.xScale = target.x < from.x ? -1 : 1
        agent.node.run(.sequence([
            .move(to: target, duration: hypot(target.x - from.x, target.y - from.y) / speed),
            .wait(forDuration: .random(in: 0...1.2)),
            .run { [unowned self, unowned agent] in wander(agent) },
        ]), withKey: "wander")
    }

    private func fire() {
        guard let shooter = agents.indices.randomElement(),
              let target = agents.indices.filter({ $0 != shooter }).randomElement() else { return }
        let from = agents[shooter].node.position
        let to = agents[target].node.position
        let distance = max(hypot(to.x - from.x, to.y - from.y), 1)
        let direction = CGVector(dx: (to.x - from.x) / distance, dy: (to.y - from.y) / distance)
        agents[shooter].sprite.xScale = direction.dx < 0 ? -1 : 1

        let bullet = Bullet(color: agents[shooter].kind.tint, size: CGSize(width: pixel * 1.5, height: pixel * 1.5))
        bullet.shooter = shooter
        bullet.direction = direction
        bullet.position = from
        addChild(bullet)
        let reach = hypot(size.width, size.height)
        bullet.run(.sequence([
            .move(by: CGVector(dx: direction.dx * reach, dy: direction.dy * reach), duration: reach / (pixel * 170)),
            .removeFromParent(),
        ]))
    }

    private func hit(_ agent: Agent, direction: CGVector) {
        let margin = pixel * 10
        let from = agent.node.position
        let landing = CGPoint(
            x: min(max(from.x + direction.dx * pixel * 14, margin), size.width - margin),
            y: min(max(from.y + direction.dy * pixel * 14, margin), size.height - margin))
        let knockback = SKAction.move(to: landing, duration: 0.25)
        knockback.timingMode = .easeOut
        agent.node.run(.sequence([
            knockback,
            .wait(forDuration: 0.4),
            .run { [unowned self, unowned agent] in wander(agent) },
        ]), withKey: "wander")
        agent.sprite.run(.rotate(byAngle: direction.dx < 0 ? 2 * .pi : -2 * .pi, duration: 0.45))
        agent.sprite.run(.repeat(.sequence([
            .fadeAlpha(to: 0.2, duration: 0.05),
            .fadeAlpha(to: 1, duration: 0.05),
        ]), count: 3))

        for _ in 0..<6 {
            let bit = SKSpriteNode(color: agent.kind.tint, size: CGSize(width: pixel, height: pixel))
            bit.position = from
            addChild(bit)
            let angle = CGFloat.random(in: 0..<(2 * .pi))
            let reach = pixel * .random(in: 6...14)
            bit.run(.sequence([
                .group([
                    .move(by: CGVector(dx: cos(angle) * reach, dy: sin(angle) * reach), duration: 0.4),
                    .fadeOut(withDuration: 0.4),
                ]),
                .removeFromParent(),
            ]))
        }
        if Bool.random() { say(Self.hitLines.randomElement()!, agent) }
    }

    private func say(_ text: String, _ agent: Agent) {
        agent.node.childNode(withName: "bubble")?.removeFromParent()
        let label = SKLabelNode(fontNamed: "Menlo-Bold")
        label.text = text
        label.fontSize = 12
        label.fontColor = .white
        label.verticalAlignmentMode = .center
        let bubble = SKShapeNode(rectOf: CGSize(width: label.frame.width + 14, height: 22), cornerRadius: 2)
        bubble.name = "bubble"
        bubble.fillColor = SKColor(white: 0, alpha: 0.6)
        bubble.lineWidth = 0
        bubble.position = CGPoint(x: 0, y: agent.sprite.size.height / 2 + 30)
        bubble.addChild(label)
        agent.node.addChild(bubble)
        bubble.run(.sequence([.wait(forDuration: 1.6), .fadeOut(withDuration: 0.3), .removeFromParent()]))
    }
}

private final class Bullet: SKSpriteNode {
    var shooter = 0
    var direction = CGVector.zero
}

/// The node moves and carries the name tag. Only the sprite flips and spins.
private final class Agent {
    let kind: AgentKind
    let node = SKNode()
    let sprite: SKSpriteNode

    init(kind: AgentKind, pixel: CGFloat) {
        self.kind = kind
        let frames = kind.legs.map { kind.texture(rows: kind.body + $0) }
        let size = frames[0].size()
        sprite = SKSpriteNode(texture: frames[0], size: CGSize(width: size.width * pixel, height: size.height * pixel))
        sprite.run(.repeatForever(.animate(with: frames, timePerFrame: 0.14)))
        node.addChild(sprite)

        let tag = SKLabelNode(fontNamed: "Menlo-Bold")
        tag.text = kind.name
        tag.fontSize = 11
        tag.fontColor = SKColor(white: 1, alpha: 0.6)
        tag.position = CGPoint(x: 0, y: sprite.size.height / 2 + 6)
        node.addChild(tag)
    }
}

/// Pixel art for one agent: body rows, then two sets of leg rows for the walk.
private struct AgentKind {
    let name: String
    let tint: SKColor
    let palette: [Character: UInt32]
    let body: [String]
    let legs: [[String]]

    func texture(rows: [String]) -> SKTexture {
        let width = rows[0].count
        var bytes = [UInt8](repeating: 0, count: width * rows.count * 4)
        for (y, row) in rows.enumerated() {
            for (x, key) in row.enumerated() {
                guard let rgb = palette[key] else { continue }
                let index = (y * width + x) * 4
                bytes[index] = UInt8(rgb >> 16 & 0xFF)
                bytes[index + 1] = UInt8(rgb >> 8 & 0xFF)
                bytes[index + 2] = UInt8(rgb & 0xFF)
                bytes[index + 3] = 255
            }
        }
        let texture = SKTexture(data: Data(bytes), size: CGSize(width: width, height: rows.count), flipped: true)
        texture.filteringMode = .nearest
        return texture
    }

    static let all = [
        AgentKind(
            name: "claude",
            tint: SKColor(red: 0.85, green: 0.47, blue: 0.34, alpha: 1),
            palette: ["X": 0xD97757, "D": 0x2B1A14],
            body: [
                "..XXXXXXXX..",
                ".XXXXXXXXXX.",
                ".XXDXXXXDXX.",
                ".XXDXXXXDXX.",
                "XXXXXXXXXXXX",
                "XXXXXXXXXXXX",
                ".XXXXXXXXXX.",
                ".XXXXXXXXXX.",
            ],
            legs: [
                [".X.X....X.X.", ".X.X....X.X."],
                ["..X.X..X.X..", "..X.X..X.X.."],
            ]),
        AgentKind(
            name: "codex",
            tint: SKColor(red: 0.06, green: 0.64, blue: 0.5, alpha: 1),
            palette: ["W": 0xF4F4F0, "D": 0x1A1A1A, "G": 0x10A37F],
            body: [
                "....GGGG....",
                "..WWWWWWWW..",
                ".WWWWWWWWWW.",
                ".WDDDDDDDDW.",
                ".WDGDDDDGDW.",
                ".WDDDDDDDDW.",
                ".WWWWWWWWWW.",
                "..WWWWWWWW..",
            ],
            legs: [
                ["..WW....WW..", "..WW....WW.."],
                ["...WW..WW...", "...WW..WW..."],
            ]),
        AgentKind(
            name: "pi",
            tint: SKColor(red: 0.61, green: 0.43, blue: 1, alpha: 1),
            palette: ["P": 0x9B6DFF, "D": 0x1E1433],
            body: [
                "PPPPPPPPPPPP",
                "PPPPPPPPPPPP",
                ".PPDPPPPDPP.",
                ".PPDPPPPDPP.",
                "..PP....PP..",
                "..PP....PP..",
                "..PP....PP..",
                "..PP....PP..",
            ],
            legs: [
                ["..PP....PPP.", ".PPP........"],
                [".PPP....PP..", "........PPP."],
            ]),
        AgentKind(
            name: "cursor",
            tint: SKColor(white: 0.95, alpha: 1),
            palette: ["W": 0xFFFFFF, "D": 0x111111],
            body: [
                "D...........",
                "DD..........",
                "DWD.........",
                "DWWD........",
                "DWWWD.......",
                "DWWWWD......",
                "DWWWWWD.....",
                "DWWWWWWD....",
                "DWWWDDDDD...",
                "DWDDWD......",
                "DD..DWD.....",
                "....DDD.....",
            ],
            legs: [
                [".W....W.....", ".W....W....."],
                ["..W..W......", "..W..W......"],
            ]),
    ]
}
