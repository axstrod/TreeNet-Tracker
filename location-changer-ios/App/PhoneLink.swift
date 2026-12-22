import Foundation
import LocationCore

struct Spot: Codable, Equatable {
    var latitude: Double
    var longitude: Double
}

enum LinkError: Error, Equatable {
    case pairing(String)
    case unreachable(String)
    case imageNeeded
    case image(String)
    case lost(String)
}

/// A connection from the app to the phone it runs on. Every call blocks, so stay off the main thread.
protocol PhoneLink: AnyObject {
    func set(_ spot: Spot) throws
    func clear() throws
    func close()
}

final class CoreLink: PhoneLink {
    /// Where the loopback VPN makes the phone reachable from itself. `loopback.yaml` sets the same address.
    static let address = "10.7.0.1"

    private var session: OpaquePointer?

    static func checkPairing(_ file: Data) throws {
        try call { message, capacity in
            file.withUnsafeBytes {
                lc_check_pairing($0.bindMemory(to: UInt8.self).baseAddress, file.count, message, capacity)
            }
        }
    }

    init(pairing: Data, ports: [UInt16], imageFolder: URL, cryptex: Bool) throws {
        var opened: OpaquePointer?
        try Self.call { message, capacity in
            pairing.withUnsafeBytes {
                lc_open(
                    $0.bindMemory(to: UInt8.self).baseAddress, pairing.count, Self.address,
                    ports, ports.count, imageFolder.path, cryptex, &opened, message, capacity)
            }
        }
        session = opened
    }

    func set(_ spot: Spot) throws {
        guard let session else { throw LinkError.lost("closed") }
        try Self.call { lc_set(session, spot.latitude, spot.longitude, $0, $1) }
    }

    func clear() throws {
        guard let session else { throw LinkError.lost("closed") }
        try Self.call { lc_clear(session, $0, $1) }
    }

    func close() {
        lc_close(session)
        session = nil
    }

    deinit { close() }

    private static func call(_ body: (UnsafeMutablePointer<CChar>, Int) -> Int32) throws {
        var buffer = [CChar](repeating: 0, count: 512)
        let result = buffer.withUnsafeMutableBufferPointer { body($0.baseAddress!, $0.count) }
        let detail = String(cString: buffer)
        switch result {
        case 0: return
        case 1: throw LinkError.pairing(detail)
        case 2: throw LinkError.unreachable(detail)
        case 3: throw LinkError.imageNeeded
        case 4: throw LinkError.image(detail)
        default: throw LinkError.lost(detail)
        }
    }
}
