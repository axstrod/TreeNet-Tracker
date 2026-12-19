import SwiftUI
import AppIntents

/// App state shared by the screens and the Siri / CarPlay shortcuts.
@MainActor
final class LightStore: ObservableObject {
    static let shared = LightStore()

    // Saved settings
    @Published var host: String { didSet { defaults.set(host, forKey: Keys.host) } }
    @Published var looks: [Look] { didSet { save(looks, Keys.looks); refreshSiriPhrases() } }
    @Published var stars: [Star] { didSet { save(stars, Keys.stars) } }
    @Published var current: Look { didSet { save(current, Keys.current) } }
    @Published var lastLookID: UUID? { didSet { defaults.set(lastLookID?.uuidString, forKey: Keys.lastLook) } }

    // Live info from the controller
    @Published var effectNames: [Int: String] = FallbackEffects.names
    @Published var paletteNames: [Int: String] = [0: "Default"]
    @Published var deviceName: String?
    @Published var ledCount: Int?
    @Published var firmware: String?
    @Published var connected = false
    @Published var lastError: String?

    private let defaults = UserDefaults.standard
    private var pendingSend: Task<Void, Never>?

    private enum Keys {
        static let host = "host", looks = "looks", stars = "stars", current = "current", lastLook = "lastLook"
    }

    private init() {
        host = defaults.string(forKey: Keys.host) ?? ""
        looks = Self.load([Look].self, defaults.data(forKey: Keys.looks)) ?? Look.defaults
        stars = Self.load([Star].self, defaults.data(forKey: Keys.stars)) ?? []
        current = Self.load(Look.self, defaults.data(forKey: Keys.current)) ?? Look.defaults[0]
        if let s = defaults.string(forKey: Keys.lastLook) { lastLookID = UUID(uuidString: s) }
    }

    var client: WLEDClient { WLEDClient(host: host) }

    var sortedEffects: [(id: Int, name: String)] {
        effectNames
            .filter { !$0.value.isEmpty && $0.value != "RSVD" && $0.value != "-" }
            .map { (id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var sortedPalettes: [(id: Int, name: String)] {
        paletteNames.map { (id: $0.key, name: $0.value) }.sorted { $0.id < $1.id }
    }

    // MARK: Controller

    /// Checks the controller and loads its effect and palette lists.
    func connect() async {
        guard !host.isEmpty else { connected = false; return }
        do {
            let info = try await client.info()
            deviceName = info.name
            ledCount = info.leds?.count
            firmware = info.ver
            connected = true
            lastError = nil
            if let fx = try? await client.effects() {
                var map: [Int: String] = [:]
                for (i, name) in fx.enumerated() { map[i] = name.components(separatedBy: "@").first ?? name }
                effectNames = map
            }
            if let pals = try? await client.palettes() {
                var map: [Int: String] = [:]
                for (i, name) in pals.enumerated() { map[i] = name }
                paletteNames = map
            }
        } catch {
            connected = false
            lastError = error.localizedDescription
        }
    }

    /// Sends the current look, waiting briefly so dragging a slider doesn't flood the controller.
    func sendCurrentSoon() {
        pendingSend?.cancel()
        let payload = current.wledPayload()
        pendingSend = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.send(payload)
        }
    }

    @discardableResult
    func send(_ payload: [String: Any]) async -> Bool {
        do {
            try await client.send(payload)
            connected = true
            lastError = nil
            return true
        } catch {
            connected = false
            lastError = error.localizedDescription
            return false
        }
    }

    func apply(_ look: Look) async throws {
        try await client.send(look.wledPayload())
        current = look
        lastLookID = look.id
        connected = true
        lastError = nil
    }

    func setPower(_ on: Bool) async throws {
        try await client.send(["on": on, "transition": 7])
        current.on = on
    }

    /// Nudges speed up or down by `delta` (on a 0...255 scale).
    func nudgeSpeed(_ delta: Int) async throws -> Int {
        let live = try? await client.state()
        let now = live?.seg?.first?.sx ?? current.speed
        let next = max(0, min(255, now + delta))
        try await client.send(["seg": [["id": 0, "sx": next]]])
        current.speed = next
        return next
    }

    func nudgeBrightness(_ delta: Int) async throws -> Int {
        let live = try? await client.state()
        let now = live?.bri ?? current.brightness
        let next = max(5, min(255, now + delta))
        try await client.send(["on": true, "bri": next])
        current.brightness = next
        current.on = true
        return next
    }

    func nextLook() async throws -> Look? {
        guard !looks.isEmpty else { return nil }
        let idx = looks.firstIndex { $0.id == lastLookID }.map { ($0 + 1) % looks.count } ?? 0
        let look = looks[idx]
        try await apply(look)
        return look
    }

    func sendDesign() async throws {
        try await client.sendPixels(stars.map { $0.color }, brightness: current.brightness)
        connected = true
        lastError = nil
    }

    // MARK: Looks

    func saveCurrent(as name: String) {
        var look = current
        look.id = UUID()
        look.name = name
        looks.append(look)
        lastLookID = look.id
    }

    func updateLook(_ look: Look) {
        if let i = looks.firstIndex(where: { $0.id == look.id }) { looks[i] = look }
    }

    func restoreDefaultLooks() {
        let names = Set(looks.map { $0.name.lowercased() })
        looks.append(contentsOf: Look.defaults.filter { !names.contains($0.name.lowercased()) })
    }

    private func refreshSiriPhrases() {
        StarLightShortcuts.updateAppShortcutParameters()
    }

    // MARK: Persistence

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
