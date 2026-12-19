import Foundation

enum WLEDError: LocalizedError {
    case noHost
    case badURL
    case http(Int)

    var errorDescription: String? {
        switch self {
        case .noHost: return "No controller set. Open the Car tab and pick your WLED controller."
        case .badURL: return "That controller address doesn't look right."
        case .http(let code): return "The controller answered with error \(code)."
        }
    }
}

struct WLEDSegment: Decodable {
    var id: Int?
    var start: Int?
    var stop: Int?
    var len: Int?
    var fx: Int?
    var sx: Int?
    var ix: Int?
    var pal: Int?
    var grp: Int?
    var spc: Int?
    var col: [[Int]]?
}

struct WLEDState: Decodable {
    var on: Bool?
    var bri: Int?
    var seg: [WLEDSegment]?
}

struct WLEDInfo: Decodable {
    struct Leds: Decodable { var count: Int? }
    var name: String?
    var ver: String?
    var leds: Leds?
}

/// Talks to a WLED controller (ESP32) using its JSON API over Wi-Fi.
/// API reference: https://kno.wled.ge/interfaces/json-api/
struct WLEDClient {
    let host: String

    init(host: String) {
        var h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.hasPrefix("http://") { h.removeFirst(7) }
        if h.hasPrefix("https://") { h.removeFirst(8) }
        while h.hasSuffix("/") { h.removeLast() }
        self.host = h
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 8
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private func url(_ path: String) throws -> URL {
        guard !host.isEmpty else { throw WLEDError.noHost }
        guard let u = URL(string: "http://\(host)\(path)") else { throw WLEDError.badURL }
        return u
    }

    private func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        let (data, response) = try await Self.session.data(from: try url(path))
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 { throw WLEDError.http(http.statusCode) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func state() async throws -> WLEDState { try await get("/json/state", as: WLEDState.self) }
    func info() async throws -> WLEDInfo { try await get("/json/info", as: WLEDInfo.self) }

    /// Effect names; the index in the list is the effect id.
    func effects() async throws -> [String] { try await get("/json/effects", as: [String].self) }
    func palettes() async throws -> [String] { try await get("/json/palettes", as: [String].self) }

    func send(_ body: [String: Any]) async throws {
        var request = URLRequest(url: try url("/json/state"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, response) = try await Self.session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 { throw WLEDError.http(http.statusCode) }
    }

    /// Paints every LED with its own color (the designer's layout). Sent in chunks
    /// so big headliners don't overflow the controller's request buffer.
    func sendPixels(_ colors: [RGB], brightness: Int) async throws {
        let chunk = 64
        var start = 0
        var first = true
        repeat {
            let end = min(start + chunk, colors.count)
            var arr: [Any] = [start]
            if start < end { arr.append(contentsOf: colors[start..<end].map { $0.hex }) }
            var body: [String: Any] = ["seg": [["id": 0, "i": arr] as [String: Any]]]
            if first {
                body["on"] = true
                body["bri"] = max(1, brightness)
                body["seg"] = [["id": 0, "fx": 0, "grp": 1, "spc": 0, "frz": false, "i": arr] as [String: Any]]
            }
            try await send(body)
            first = false
            start = end
        } while start < colors.count
    }
}
