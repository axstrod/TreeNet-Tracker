import Foundation
import SwiftUI

/// Holds the phone at the chosen spot, and says what to do when it can't.
@MainActor
final class Engine: ObservableObject {
    enum Phase: Equatable {
        case off
        case working(String)
        case on
        case failed(Problem)
    }

    enum Problem: Equatable {
        case pairing, vpn, mobileData, noAnswer, download, image(String), other(String)

        var title: String {
            switch self {
            case .pairing: "Set up with your PC again"
            case .vpn: "Turn on the loopback VPN"
            case .mobileData: "Use Airplane Mode to connect"
            case .noAnswer: "Your iPhone didn't answer"
            case .download: "Get online to finish setup"
            case .image: "Apple's developer files didn't load"
            case .other: "The connection broke"
            }
        }

        var steps: String {
            switch self {
            case .pairing:
                "Plug in to your PC, open Location Changer there and choose “Set up the iPhone app”."
            case .vpn:
                "Open Clash Mi, turn it on with the loopback profile selected, then come back."
            case .mobileData:
                "iOS only allows the first connection on Wi-Fi or in Airplane Mode. Turn on Airplane Mode, try again, and turn it off once your location has changed."
            case .noAnswer:
                "Try again. If that doesn't help, restart your iPhone and turn Clash Mi back on."
            case .download:
                "The app needs Apple's developer files, about 20 MB, the first time. Connect to Wi-Fi and try again."
            case .image(let detail):
                "Connect to Wi-Fi and try again. (\(detail))"
            case .other(let detail):
                "Try again. (\(detail))"
            }
        }
    }

    @Published private(set) var phase: Phase = .off
    @Published private(set) var target: Spot?
    @Published private(set) var isPaired = false

    private static let resend = Duration.seconds(3)
    private static let retry = Duration.seconds(6)
    /// Quick drops fix themselves, so only say something once a few tries have failed.
    private static let triesBeforeWarning = 3

    private let keepAlive = KeepAlive()
    private let network = NetworkWatch()
    private let ports = PairingPorts()
    private let queue = DispatchQueue(label: "phone-link")
    private var link: PhoneLink?
    private var task: Task<Void, Never>?

    private static let pairingURL = URL.documentsDirectory.appending(path: "pairing.plist")

    init() { checkPairing() }

    func checkPairing() {
        isPaired = (try? Data(contentsOf: Self.pairingURL)).map { (try? CoreLink.checkPairing($0)) != nil } ?? false
        if isPaired, phase == .failed(.pairing) { phase = .off }
    }

    func importPairing(from url: URL) throws {
        let allowed = url.startAccessingSecurityScopedResource()
        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
        let file = try Data(contentsOf: url)
        try CoreLink.checkPairing(file)
        try file.write(to: Self.pairingURL, options: .atomic)
        checkPairing()
    }

    func move(to spot: Spot) {
        target = spot
        keepAlive.start()
        let previous = task
        previous?.cancel()
        if phase != .on { phase = .working("Connecting") }
        task = Task {
            await previous?.value
            await hold(spot)
        }
    }

    func restore() {
        target = nil
        let previous = task
        previous?.cancel()
        phase = .working("Going back")
        task = Task {
            await previous?.value
            if let link { try? await run { try link.clear() } }
            closeLink()
            guard !Task.isCancelled else { return }
            keepAlive.stop()
            phase = .off
        }
    }

    /// Keeps sending the spot, and reconnects when the connection drops after it worked.
    private func hold(_ spot: Spot) async {
        var worked = phase == .on
        var failures = 0
        while !Task.isCancelled {
            do {
                if link == nil { link = try await connect() }
                guard !Task.isCancelled, let link else { return }
                try await run { try link.set(spot) }
                guard !Task.isCancelled else { return }
                worked = true
                failures = 0
                phase = .on
                try? await Task.sleep(for: Self.resend)
            } catch {
                closeLink()
                guard !Task.isCancelled else { return }
                let problem = await explain(error)
                guard !Task.isCancelled else { return }
                failures += 1
                guard worked, problem != .pairing else {
                    phase = .failed(problem)
                    keepAlive.stop()
                    return
                }
                if failures < Self.triesBeforeWarning {
                    phase = .working("Reconnecting")
                } else {
                    phase = .failed(problem)
                    if failures == Self.triesBeforeWarning {
                        keepAlive.notify("Your real location is showing", "\(problem.title). \(problem.steps)")
                    }
                }
                try? await Task.sleep(for: Self.retry)
            }
        }
    }

    private func connect() async throws -> PhoneLink {
        #if DEBUG
        if let demo = Demo.current { return try demo.link() }
        #endif
        guard let pairing = try? Data(contentsOf: Self.pairingURL) else { throw LinkError.pairing("no file") }
        do {
            return try await open(pairing, [PairingPorts.usual])
        } catch LinkError.unreachable(let detail) {
            let others = await ports.find()
            guard !others.isEmpty else { throw LinkError.unreachable(detail) }
            return try await open(pairing, others)
        }
    }

    private func open(_ pairing: Data, _ ports: [UInt16]) async throws -> PhoneLink {
        let attempt: () throws -> PhoneLink = {
            try CoreLink(
                pairing: pairing, ports: ports, imageFolder: ImageFiles.folder, cryptex: ImageFiles.usesCryptex)
        }
        do {
            return try await run(attempt)
        } catch LinkError.imageNeeded {
            phase = .working("Downloading Apple's developer files")
            try await ImageFiles.download()
            phase = .working("Getting your iPhone ready")
            do {
                return try await run(attempt)
            } catch LinkError.image(let detail) {
                ImageFiles.remove()  // so the next try downloads current files
                throw LinkError.image(detail)
            }
        }
    }

    private func explain(_ error: Error) async -> Problem {
        switch error as? LinkError {
        case .pairing: return .pairing
        case .image(let detail): return .image(detail)
        case .imageNeeded: return .download
        case .unreachable, .lost:
            let working = (try? await run { Loopback.isWorking() }) ?? false
            if !working { return .vpn }
            if network.isOnlyMobileData { return .mobileData }
            if case .lost(let detail) = error as? LinkError { return .other(detail) }
            return .noAnswer
        case nil: return .download
        }
    }

    private func closeLink() {
        guard let link else { return }
        self.link = nil
        queue.async { link.close() }
    }

    private func run<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }

    #if DEBUG
    func show(_ demo: Demo) {
        isPaired = demo != .setup
        switch demo {
        case .setup: break
        case .on: move(to: Demo.spot)
        case .failed:
            target = Demo.spot
            phase = .failed(.mobileData)
        }
    }
    #endif
}

#if DEBUG
/// Stand-ins for the simulator, which has no developer connection. Run with `-demo on`.
enum Demo: String {
    case setup, on, failed

    static let spot = Spot(latitude: 36.9583, longitude: -122.0173)
    static var current: Demo? { UserDefaults.standard.string(forKey: "demo").flatMap(Demo.init) }

    private final class FakeLink: PhoneLink {
        func set(_ spot: Spot) throws {}
        func clear() throws {}
        func close() {}
    }

    func link() throws -> PhoneLink { FakeLink() }
}
#endif
