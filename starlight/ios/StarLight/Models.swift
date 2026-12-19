import SwiftUI

/// A plain RGB color that can be saved and sent to WLED.
struct RGB: Codable, Hashable {
    var r: Int
    var g: Int
    var b: Int

    static let black = RGB(r: 0, g: 0, b: 0)
    static let white = RGB(r: 255, g: 255, b: 255)
    static let warmWhite = RGB(r: 255, g: 180, b: 100)

    var color: Color {
        Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
    }

    var hex: String { String(format: "%02X%02X%02X", r, g, b) }
    var array: [Int] { [r, g, b] }

    init(r: Int, g: Int, b: Int) {
        self.r = max(0, min(255, r))
        self.g = max(0, min(255, g))
        self.b = max(0, min(255, b))
    }

    init(_ color: Color) {
        let ui = UIColor(color)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        ui.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        self.init(r: Int((red * 255).rounded()), g: Int((green * 255).rounded()), b: Int((blue * 255).rounded()))
    }

    init(array: [Int]) {
        self.init(r: array.count > 0 ? array[0] : 0,
                  g: array.count > 1 ? array[1] : 0,
                  b: array.count > 2 ? array[2] : 0)
    }
}

/// "How many stars turn on": WLED segment spacing. 0 = every LED, 1 = every 2nd, etc.
enum StarsLit: Int, CaseIterable, Identifiable, Codable {
    case all = 0, half = 1, third = 2, quarter = 3

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .all: return "All"
        case .half: return "1 in 2"
        case .third: return "1 in 3"
        case .quarter: return "1 in 4"
        }
    }
}

/// A saved lighting look (a preset). These are what Siri and CarPlay can switch between.
struct Look: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var on: Bool = true
    var brightness: Int = 160      // 0...255
    var effect: Int = 0            // WLED effect id
    var palette: Int = 0           // WLED palette id (0 = default)
    var speed: Int = 128           // 0...255
    var intensity: Int = 128       // 0...255 (twinkle density / effect amount)
    var colors: [RGB] = [.white, .black, .black]
    var starsLit: StarsLit = .all

    func wledPayload() -> [String: Any] {
        var cols = colors.map { $0.array }
        while cols.count < 3 { cols.append([0, 0, 0]) }
        return [
            "on": on,
            "bri": max(1, brightness),
            "transition": 7,
            "seg": [[
                "id": 0,
                "on": true,
                "frz": false,
                "fx": effect,
                "pal": palette,
                "sx": speed,
                "ix": intensity,
                "col": Array(cols.prefix(3)),
                "grp": 1,
                "spc": starsLit.rawValue
            ] as [String: Any]]
        ]
    }

    static let defaults: [Look] = [
        Look(name: "Galaxy", brightness: 150, effect: 80, palette: 0, speed: 90, intensity: 140,
             colors: [RGB(r: 120, g: 140, b: 255), RGB(r: 200, g: 80, b: 255), RGB(r: 255, g: 255, b: 255)]),
        Look(name: "Calm White", brightness: 90, effect: 17, speed: 40, intensity: 90,
             colors: [.warmWhite, .black, .black]),
        Look(name: "Red Pulse", brightness: 180, effect: 2, speed: 120, intensity: 128,
             colors: [RGB(r: 255, g: 0, b: 0), .black, .black]),
        Look(name: "Rainbow Drift", brightness: 140, effect: 9, speed: 60, intensity: 128,
             colors: [.white, .black, .black]),
        Look(name: "Shooting Stars", brightness: 170, effect: 76, speed: 150, intensity: 120,
             colors: [.white, RGB(r: 0, g: 0, b: 40), .black], starsLit: .all),
        Look(name: "Ocean", brightness: 140, effect: 101, palette: 0, speed: 100, intensity: 128,
             colors: [RGB(r: 0, g: 120, b: 255), RGB(r: 0, g: 255, b: 200), .black]),
    ]
}

/// One star in the headliner designer. x/y are 0...1 across the roof.
/// Its position in the list is its LED number in the wiring chain.
struct Star: Codable, Identifiable, Hashable {
    var id = UUID()
    var x: Double
    var y: Double
    var color: RGB
    var phase: Double = Double.random(in: 0...(2 * .pi))
}

/// Built-in effect names used before the controller is reached.
enum FallbackEffects {
    static let names: [Int: String] = [
        0: "Solid", 2: "Breathe", 8: "Colorloop", 9: "Rainbow", 12: "Fade", 17: "Twinkle",
        18: "Dissolve", 20: "Sparkle", 38: "Aurora", 42: "Fireworks", 74: "Colortwinkles",
        75: "Lake", 76: "Meteor", 80: "Twinklefox", 81: "Twinklecat", 87: "Glitter",
        88: "Candle", 89: "Fireworks Starburst", 101: "Pacifica", 106: "Twinkleup",
    ]
}
