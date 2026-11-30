import SpriteKit

/// Pixel art from text grids, a 3×5 font, and a soft glow texture.
enum Pixels {
    static let ink: UInt32 = 0x14121A

    /// `rows` hold palette keys and `.` is transparent. `outline` adds a 1 px
    /// rim. `flat` paints every filled pixel one color, for hit flashes.
    static func texture(_ rows: [String], palette: [Character: UInt32], outline: UInt32? = ink, flat: UInt32? = nil) -> SKTexture {
        let pad = outline == nil ? 0 : 1
        let width = rows[0].count + pad * 2
        var cells = [UInt32?](repeating: nil, count: width * (rows.count + pad * 2))
        for (y, row) in rows.enumerated() {
            precondition(row.count == rows[0].count, "Uneven sprite row: \(row)")
            for (x, key) in row.enumerated() where key != "." {
                guard let color = palette[key] else { preconditionFailure("Unknown sprite key: \(key)") }
                cells[(y + pad) * width + x + pad] = color
            }
        }
        if let outline {
            let filled = cells
            for index in cells.indices where filled[index] == nil {
                let x = index % width
                let neighbors = [x > 0 ? index - 1 : -1, x < width - 1 ? index + 1 : -1, index - width, index + width]
                if neighbors.contains(where: { filled.indices.contains($0) && filled[$0] != nil }) {
                    cells[index] = outline
                }
            }
        }
        if let flat { cells = cells.map { $0 == nil ? nil : flat } }
        return texture(cells: cells, width: width)
    }

    static func texture(cells: [UInt32?], width: Int) -> SKTexture {
        var bytes = [UInt8](repeating: 0, count: cells.count * 4)
        for (index, cell) in cells.enumerated() {
            guard let rgb = cell else { continue }
            bytes[index * 4] = UInt8(rgb >> 16 & 0xFF)
            bytes[index * 4 + 1] = UInt8(rgb >> 8 & 0xFF)
            bytes[index * 4 + 2] = UInt8(rgb & 0xFF)
            bytes[index * 4 + 3] = 255
        }
        let texture = SKTexture(data: Data(bytes), size: CGSize(width: width, height: cells.count / width), flipped: true)
        texture.filteringMode = .nearest
        return texture
    }

    private static var textCache: [String: SKTexture] = [:]

    /// White text in the 3×5 font. Tint the sprite to color it.
    static func text(_ string: String) -> SKTexture {
        if let cached = textCache[string] { return cached }
        let glyphs = string.uppercased().map { font[$0] ?? font["?"]! }
        let width = max(glyphs.count * 4 - 1, 1)
        var cells = [UInt32?](repeating: nil, count: width * 5)
        for (index, glyph) in glyphs.enumerated() {
            for (row, digit) in glyph.enumerated() {
                let bits = digit.wholeNumberValue!
                for column in 0..<3 where bits >> (2 - column) & 1 == 1 {
                    cells[row * width + index * 4 + column] = 0xFFFFFF
                }
            }
        }
        let texture = texture(cells: cells, width: width)
        if textCache.count < 400 { textCache[string] = texture }
        return texture
    }

    /// Each glyph is five rows. A digit holds the three pixels of one row as bits.
    private static let font: [Character: String] = [
        "A": "25755", "B": "65656", "C": "34443", "D": "65556", "E": "74647", "F": "74644",
        "G": "34553", "H": "55755", "I": "72227", "J": "11152", "K": "55655", "L": "44447",
        "M": "57755", "N": "65555", "O": "25552", "P": "65644", "Q": "25563", "R": "65655",
        "S": "34216", "T": "72222", "U": "55557", "V": "55552", "W": "55775", "X": "55255",
        "Y": "55222", "Z": "71247",
        "0": "75557", "1": "26227", "2": "61247", "3": "61216", "4": "55711",
        "5": "74616", "6": "34652", "7": "71222", "8": "25252", "9": "25316",
        " ": "00000", ".": "00002", ",": "00024", "!": "22202", "?": "61202", ":": "02020",
        "-": "00700", "+": "02720", "/": "11244", "(": "24442", ")": "21112", "_": "00007",
        ">": "42124", "<": "12421", "=": "07070", "'": "22000", "%": "51245", "*": "05250",
        "#": "57575",
    ]

    /// A soft white disc for additive glows.
    static let glow: SKTexture = {
        let side = 64
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let dx = (Double(x) + 0.5) / Double(side) * 2 - 1
                let dy = (Double(y) + 0.5) / Double(side) * 2 - 1
                let falloff = max(0, 1 - (dx * dx + dy * dy).squareRoot())
                let value = UInt8(255 * falloff * falloff)
                for channel in 0..<4 { bytes[(y * side + x) * 4 + channel] = value }
            }
        }
        return SKTexture(data: Data(bytes), size: CGSize(width: side, height: side))
    }()

    static let disc = circle(radius: 5, filled: true)
    static let ring = circle(radius: 9, filled: false)

    /// A filled circle or a 1 px ring, in art pixels.
    private static func circle(radius: Int, filled: Bool) -> SKTexture {
        let side = radius * 2 + 1
        var cells = [UInt32?](repeating: nil, count: side * side)
        for y in 0..<side {
            for x in 0..<side {
                let distance = (Double((x - radius) * (x - radius) + (y - radius) * (y - radius))).squareRoot()
                let isInside = filled ? distance <= Double(radius) + 0.3 : abs(distance - Double(radius)) < 0.6
                if isInside { cells[y * side + x] = 0xFFFFFF }
            }
        }
        return texture(cells: cells, width: side)
    }
}

extension SKColor {
    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: alpha)
    }
}

extension SKAction {
    func eased(_ mode: SKActionTimingMode = .easeOut) -> SKAction {
        timingMode = mode
        return self
    }
}

extension CGPoint {
    static func + (point: CGPoint, vector: CGVector) -> CGPoint {
        CGPoint(x: point.x + vector.dx, y: point.y + vector.dy)
    }

    static func - (a: CGPoint, b: CGPoint) -> CGVector {
        CGVector(dx: a.x - b.x, dy: a.y - b.y)
    }

    func distance(to other: CGPoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }
}

extension CGVector {
    init(angle: CGFloat) {
        self.init(dx: cos(angle), dy: sin(angle))
    }

    var length: CGFloat { hypot(dx, dy) }
    var angle: CGFloat { atan2(dy, dx) }

    var unit: CGVector {
        let length = max(length, 0.0001)
        return CGVector(dx: dx / length, dy: dy / length)
    }

    func rotated(by angle: CGFloat) -> CGVector {
        CGVector(dx: dx * cos(angle) - dy * sin(angle), dy: dx * sin(angle) + dy * cos(angle))
    }

    static func * (vector: CGVector, scale: CGFloat) -> CGVector {
        CGVector(dx: vector.dx * scale, dy: vector.dy * scale)
    }

    static func + (a: CGVector, b: CGVector) -> CGVector {
        CGVector(dx: a.dx + b.dx, dy: a.dy + b.dy)
    }

    static func - (a: CGVector, b: CGVector) -> CGVector {
        CGVector(dx: a.dx - b.dx, dy: a.dy - b.dy)
    }
}
