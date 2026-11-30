import SpriteKit

/// The agents the lock screen knows. A kind is awake when a process of it runs.
enum AgentID: Int, CaseIterable {
    case claude, codex, pi, cursor, grok

    var art: HeroArt { HeroArt.all[rawValue] }
}

/// Pixel art and tuning for one agent. Sizes and speeds are in art pixels.
struct HeroArt {
    let name: String
    let tint: UInt32
    let palette: [Character: UInt32]
    let body: [String]
    let legs: [[String]]
    /// The eye key turns into the lid key in the first eye row during sleep.
    let eye: Character
    let lid: Character
    let range: CGFloat
    let speed: CGFloat
    /// Things only this agent says.
    let lines: [String]
    var outline = Pixels.ink

    func frame(_ index: Int, asleep: Bool = false, flat: UInt32? = nil) -> SKTexture {
        var rows = body
        if asleep, let row = rows.firstIndex(where: { $0.contains(eye) }) {
            rows[row] = String(rows[row].map { $0 == eye ? lid : $0 })
        }
        return Pixels.texture(rows + legs[index], palette: palette, outline: outline, flat: flat)
    }

    static let all = [
        HeroArt(
            name: "claude", tint: 0xFF8A4C,
            palette: ["X": 0xD97757, "L": 0xEE9C7E, "S": 0xB85C3F, "K": 0x2B1A14],
            body: [
                "..LLXXXXXX..",
                ".LXXXXXXXXS.",
                ".XXKXXXXKXS.",
                ".XXKXXXXKXS.",
                "LXXXXXXXXXXS",
                "XXXXXXXXXXSS",
                ".XXXXXXXXSS.",
                ".XSSSSSSSSS.",
            ],
            legs: [
                [".X.S....X.S.", ".X.S....X.S."],
                ["..X.S..X.S..", "..X.S..X.S.."],
            ],
            eye: "K", lid: "X", range: 34, speed: 30,
            lines: ["you're absolutely right!", "let me think...", "great question"]),
        HeroArt(
            name: "codex", tint: 0x3DDC84,
            palette: ["W": 0xF4F4F0, "w": 0xC9C9C2, "K": 0x1A1A1A, "G": 0x10A37F, "g": 0x7CF2C8],
            body: [
                "....GGGG....",
                "..WWWWWWWW..",
                ".WWWWWWWWWw.",
                ".WKKKKKKKKw.",
                ".WKgKKKKgKw.",
                ".WKKKKKKKKw.",
                ".WWWWWWWWww.",
                "..wwwwwwww..",
            ],
            legs: [
                ["..WW....Ww..", "..WW....Ww.."],
                ["...WW..Ww...", "...WW..Ww..."],
            ],
            eye: "g", lid: "K", range: 44, speed: 26,
            lines: ["running in sandbox", "apply_patch", "tests pass (probably)"]),
        HeroArt(
            name: "pi", tint: 0xB48CFF,
            palette: ["P": 0x9B6DFF, "L": 0xC2A6FF, "S": 0x6E44D6, "K": 0x1E1433],
            body: [
                "LLPPPPPPPPPS",
                "LPPPPPPPPPSS",
                ".PPKPPPPKPS.",
                ".PPKPPPPKPS.",
                "..PS....PS..",
                "..PS....PS..",
                "..PS....PS..",
                "..PS....PS..",
            ],
            legs: [
                ["..PS....PSS.", ".PPS........"],
                [".PPS....PS..", "........PSS."],
            ],
            eye: "K", lid: "P", range: 40, speed: 24,
            lines: ["3.14159", "minimal is best", "no mcp needed"]),
        HeroArt(
            name: "cursor", tint: 0xDCE6FF,
            palette: ["W": 0xFFFFFF, "w": 0xC8CCD8, "K": 0x111111],
            body: [
                "W.........",
                "WW........",
                "WWW.......",
                "WWWW......",
                "WWWWW.....",
                "WKWKWW....",
                "WWWWWWW...",
                "WWWWWWWW..",
                "WWWWWw....",
                "WW.WWw....",
                "W...WWw...",
                "....WWw...",
            ],
            legs: [
                [".w...w...."],
                ["..w.w....."],
            ],
            eye: "K", lid: "W", range: 3, speed: 46,
            lines: ["tab tab tab", "accept all", "composer time"]),
        HeroArt(
            name: "grok", tint: 0xE8EEF5,
            palette: ["B": 0x1A1A1E, "W": 0xFFFFFF, "E": 0xFFFFFF],
            body: [
                "....BBBB....",
                "..BBBBBBBW..",
                ".BBBBBBBWBB.",
                ".BEEBBBWBBB.",
                "BBEEBBWBBBBB",
                "BBBBBWBBEEBB",
                ".BBBWBBBEEB.",
                ".BBWBBBBBBB.",
                "..WBBBBBBB..",
                "....BBBB....",
            ],
            legs: [
                ["...B....B...", "...B....B..."],
                ["....B..B....", "....B..B...."],
            ],
            eye: "E", lid: "B", range: 20, speed: 30,
            lines: ["based", "source: trust me", "fun mode on", "roasted"],
            outline: 0xFFFFFF),
    ]

    /// Grok's rocket.
    static let rocket = Pixels.texture(
        ["..W..", ".WWW.", ".WBW.", ".WWW.", ".WWW.", "RWWWR", "R.Y.R"],
        palette: ["W": 0xF2F2F2, "B": 0x4DA3FF, "R": 0xFF4D4D, "Y": 0xFFD23F])
}

enum BugKind {
    case beetle, glitch, boss
}

/// Pixel art for the bugs. Beetles and the boss walk on two frames.
enum BugArt {
    static let beetlePalette: [Character: UInt32] = ["B": 0x8FE043, "b": 0x55A626, "R": 0xFF4D4D]
    static let beetle = [
        ["..b...b..", "...R.R...", "..BBBBB..", "b.BBbBB.b", ".bBBbBBb.", "b.BBbBB.b", ".bBbbbBb.", "..b...b.."],
        [".b.....b.", "...R.R...", "..BBBBB..", ".bBBbBBb.", "b.BBbBB.b", ".bBBbBBb.", "b.BbbbB.b", ".b.....b."],
    ]

    static let bossPalette: [Character: UInt32] = [
        "R": 0xFF5C5C, "r": 0xC23B3B, "G": 0x3DDC84, "g": 0x25A35C, "Y": 0xFFD23F, "W": 0xFFFFFF, "K": 0x16121A,
    ]
    private static let bossBody = [
        "...RRRRRRRYGGGGGGG...",
        "..RRRRRRRRYGGGGGGGG..",
        ".RRWWRRRRRYGGGGGWWGG.",
        ".RRWKRRRRRYGGGGGKWGG.",
        "RRRRRRRRRRYGGGGGGGGGG",
        "RRRRRRRRRRYGGGGGGGGGG",
        "RRWRWRWRWRYGWGWGWGWGG",
        "RRKKKKKKKKYKKKKKKKKGG",
        "RRWRWRWRWRYGWGWGWGWGG",
        "RRRRRRRRRRYGGGGGGGGGG",
        ".rrrrrrrrrYggggggggg.",
        "..rrrrrrrrYgggggggg..",
    ]
    static let boss = [
        bossBody + ["..rr..rr.....gg..gg.."],
        bossBody + ["...rr..rr...gg..gg..."],
    ]

    /// Blocks of random neon pixels. The glitch bug flickers between them.
    static let glitch: [SKTexture] = (0..<6).map { _ in
        let colors: [UInt32?] = [0x00F0FF, 0xFF2BD6, 0xFFFFFF, 0x2B2BFF, nil]
        return Pixels.texture(cells: (0..<49).map { _ in colors.randomElement()! }, width: 7)
    }
}

/// The node moves on the floor. The body flips, squashes, and hops above it.
final class Hero {
    enum Mode {
        case patrol
        case rally(CGPoint, until: TimeInterval)
        case busy(until: TimeInterval)
    }

    let id: AgentID
    let art: HeroArt
    let node = SKNode()
    let body: SKSpriteNode
    let shadow: SKSpriteNode
    let tag: SKSpriteNode
    let frames: [SKTexture]
    let sleepFrame: SKTexture
    let whiteFrame: SKTexture
    /// The digits that orbit pi, and the time each one is ready again.
    var halo: [SKSpriteNode] = []
    var haloReady: [TimeInterval] = []

    var velocity = CGVector.zero
    var facing: CGFloat = 1
    var height: CGFloat = 0
    var lift: CGFloat = 0
    var dropIn: TimeInterval = 0
    var stretch: CGFloat = 0
    var stretchSpeed: CGFloat = 0
    var walked: CGFloat = 0
    var wasMoving = false
    var mode = Mode.patrol
    var goal = CGPoint.zero
    var home = CGPoint.zero
    var pause: TimeInterval = 0
    var cooldown: TimeInterval = .random(in: 0.5...1.5)
    var special: TimeInterval = .random(in: 6...12)
    var burst = 0
    var burstIn: TimeInterval = 0
    var dash: TimeInterval = 0
    var stun: TimeInterval = 0
    var safeUntil: TimeInterval = 0
    var spin: CGFloat = 1
    var flash: TimeInterval = 0
    var hasProcess = true
    var awakeUntil: TimeInterval = 0
    var snoreIn: TimeInterval = 1
    var strafe: CGFloat = Bool.random() ? 1 : -1
    /// Each hero keeps its own distance, so a squad does not stand on one spot.
    let reach = CGFloat.random(in: 0.75...1.3)
    weak var target: Bug?
    weak var foe: Hero?
    var foeUntil: TimeInterval = 0
    let phase = CGFloat.random(in: 0...6)

    init(id: AgentID, px: CGFloat, textScale: CGFloat) {
        self.id = id
        art = id.art
        frames = [art.frame(0), art.frame(1)]
        sleepFrame = art.frame(0, asleep: true)
        whiteFrame = art.frame(0, flat: 0xFFFFFF)
        let size = frames[0].size()
        body = SKSpriteNode(texture: frames[0], size: CGSize(width: size.width * px, height: size.height * px))
        body.anchorPoint = CGPoint(x: 0.5, y: 0)
        shadow = SKSpriteNode(texture: Pixels.disc, size: CGSize(width: px * 11, height: px * 4))
        shadow.color = .black
        shadow.colorBlendFactor = 1
        shadow.alpha = 0.35
        shadow.zPosition = -1
        node.addChild(shadow)
        // Each hero lights the floor around it in its own color.
        let light = SKSpriteNode(texture: Pixels.glow, size: CGSize(width: px * 30, height: px * 18))
        light.color = SKColor(rgb: art.tint)
        light.colorBlendFactor = 1
        light.blendMode = .add
        light.alpha = 0.22
        light.zPosition = -2
        node.addChild(light)
        node.addChild(body)

        let tagTexture = Pixels.text(art.name)
        tag = SKSpriteNode(texture: tagTexture, size: CGSize(width: tagTexture.size().width * textScale, height: tagTexture.size().height * textScale))
        tag.alpha = 0
        tag.position = CGPoint(x: 0, y: -px * 4)
        node.addChild(tag)
    }
}

final class Bug {
    let kind: BugKind
    let node = SKNode()
    let sprite: SKSpriteNode
    let frames: [SKTexture]
    let white: SKTexture
    let tint: UInt32
    let radius: CGFloat
    let maxHP: Int
    var hp: Int
    var bar: SKSpriteNode?
    var knock = CGVector.zero
    var heading = CGVector(dx: 0, dy: -1)
    var latchPoint: CGPoint?
    var seeksClock = false
    weak var prey: Hero?
    var flash: TimeInterval = 0
    var biteIn: TimeInterval = 1
    var actIn: TimeInterval = 1
    var crawled: CGFloat = 0
    var isDead = false
    var isZombie = false
    var speedScale: CGFloat = 1

    /// `scale` above 1 makes a giant bug with twice the health.
    init(kind: BugKind, px: CGFloat, scale: CGFloat = 1) {
        self.kind = kind
        switch kind {
        case .beetle:
            frames = BugArt.beetle.map { Pixels.texture($0, palette: BugArt.beetlePalette) }
            white = Pixels.texture(BugArt.beetle[0], palette: BugArt.beetlePalette, flat: 0xFFFFFF)
            tint = 0x8FE043
            hp = 2
        case .glitch:
            frames = BugArt.glitch
            white = Pixels.texture(cells: [UInt32?](repeating: 0xFFFFFF, count: 49), width: 7)
            tint = 0x00F0FF
            hp = 3
        case .boss:
            frames = BugArt.boss.map { Pixels.texture($0, palette: BugArt.bossPalette) }
            white = Pixels.texture(BugArt.boss[0], palette: BugArt.bossPalette, flat: 0xFFFFFF)
            tint = 0xFFD23F
            hp = 90
        }
        if scale > 1.2, kind != .boss { hp *= 2 }
        maxHP = hp
        let size = frames[0].size()
        let unit = kind == .boss ? px * 1.6 : px * 0.8 * scale
        sprite = SKSpriteNode(texture: frames[0], size: CGSize(width: size.width * unit, height: size.height * unit))
        radius = sprite.size.width * 0.42
        node.addChild(sprite)
    }
}

final class Shot {
    let node: SKNode
    var velocity: CGVector
    var life: TimeInterval
    var damage = 1
    var radius: CGFloat
    var trail: UInt32?
    var trailIn: TimeInterval = 0
    var spin: CGFloat = 0
    weak var homing: Bug?
    /// A duel shot hits heroes other than the one that fired it.
    weak var duelist: Hero?
    /// A mock shot hits nothing. Heroes fire them at the password field.
    var isMock = false
    /// A flame ends without sparks.
    var fizzles = true

    init(node: SKNode, velocity: CGVector, life: TimeInterval, radius: CGFloat) {
        self.node = node
        self.velocity = velocity
        self.life = life
        self.radius = radius
    }
}
