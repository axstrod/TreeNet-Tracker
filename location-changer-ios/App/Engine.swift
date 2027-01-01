import Foundation
import SwiftUI

/// Holds the phone at the chosen place, and says what to do when it can't.
///
/// While the app is open it also gets ready ahead of time: it saves Apple's files and opens the connection, so a move
/// takes effect at once.
@MainActor
final class Engine: ObservableObject {
    static let shared = Engine()

    enum Phase: Equatable {
        case off
        case working(String)
        case on
        case failed(Problem)
    }

    enum Files {
        case missing, downloading, saved
    }

    @Published private(set) var phase: Phase = .off {
        didSet {
            #if DEBUG
            if phase != oldValue { Demo.record(phase) }
            #endif
        }
    }
    @Published private(set) var target: Place?
    @Published private(set) var isPaired = false
    /// Nil until the first check.
    @Published private(set) var isClashOn: Bool?
    @Published private(set) var network = NetworkKind.none
    @Published private(set) var files: Files = ImageFiles.isSaved ? .saved : .missing
    /// The connection is open already, so nothing else matters for the next move.
    @Published private(set) var isConnected = false

    private static let resend = Duration.seconds(3)
    private static let retry = Duration.seconds(6)
    private static let recheck = Duration.seconds(3)
    /// Opening the connection early is a convenience, so a failure isn't tried again at once.
    private static let prepareAgain: TimeInterval = 30
    /// Quick drops fix themselves, so only say something once a few tries have failed.
    private static let triesBeforeWarning = 3
    /// How long a move that never worked keeps trying in the background.
    private static let patience: TimeInterval = 600

    private let keepAlive = KeepAlive()
    private let ports = PairingPorts()
    private let queue = DispatchQueue(label: "phone-link")
    private let probeQueue = DispatchQueue(label: "probe")
    private var networkWatch: NetworkWatch?
    private var link: PhoneLink? { didSet { isConnected = link != nil } }
    private var task: Task<Void, Never>?
    private var checks: Task<Void, Never>?
    private var pausing: Task<Void, Never>?
    private var download: Task<Void, Error>?
    private var isOpen = false
    private var isHolding = false
    private var isPreparing = false
    private var preparedAt = Date.distantPast
    private var hasRefreshedFiles = false

    private static let pairingURL = URL.documentsDirectory.appending(path: "pairing.plist")

    private init() {
        #if DEBUG
        if Demo.current != nil { return }
        #endif
        checkPairing()
        networkWatch = NetworkWatch { [weak self] kind in
            guard let self, kind != self.network else { return }
            self.network = kind
            self.preparedAt = .distantPast
            self.tryNow()
        }
    }

    // MARK: While the app is open

    func opened() {
        #if DEBUG
        if Demo.current != nil { return }
        #endif
        guard !isOpen else { return }
        isOpen = true
        // The Windows app may have just copied the pairing file in, or Clash Mi may have just been turned on.
        checkPairing()
        preparedAt = .distantPast
        if let target, !isHolding, case .failed = phase { move(to: target) } else { tryNow() }
        checks = Task {
            while !Task.isCancelled {
                await check()
                try? await Task.sleep(for: Self.recheck)
            }
        }
    }

    func closed() {
        isOpen = false
        checks?.cancel()
        if target == nil, !isPreparing, !isHolding { closeLink() }
    }

    private func check() async {
        if files == .missing, network == .wifi { Task { try? await saveFiles() } }
        if !isPaired { checkPairing() }
        guard phase != .on else { return }
        let isOn = await loopbackWorks()
        if !isOn, phase == .off, !isPreparing { closeLink() }
        if isClashOn == false, isOn { tryNow() }
        isClashOn = isOn
        prepare()
    }

    /// Opens the connection, and mounts Apple's files if the phone was restarted, before anyone asks for a move.
    private func prepare() {
        guard phase == .off, target == nil, link == nil, !isPreparing, isOpen, isPaired, isClashOn == true,
            network != .mobileData, files == .saved, Date().timeIntervalSince(preparedAt) > Self.prepareAgain
        else { return }
        preparedAt = Date()
        isPreparing = true
        let previous = task
        task = Task {
            await previous?.value
            if link == nil { link = try? await connect() }
            isPreparing = false
            if !isOpen, target == nil { closeLink() }
        }
    }

    func checkPairing() {
        isPaired = (try? Data(contentsOf: Self.pairingURL)).map { (try? CoreLink.checkPairing($0)) != nil } ?? false
    }

    func importPairing(from url: URL) throws {
        let allowed = url.startAccessingSecurityScopedResource()
        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
        let file = try Data(contentsOf: url)
        try CoreLink.checkPairing(file)
        try file.write(to: Self.pairingURL, options: .atomic)
        checkPairing()
    }

    func saveFiles() async throws {
        if let download { return try await download.value }
        let task = Task { try await ImageFiles.download() }
        download = task
        files = .downloading
        defer {
            download = nil
            files = ImageFiles.isSaved ? .saved : .missing
        }
        try await task.value
    }

    // MARK: Moving

    func move(to place: Place) {
        target = place
        LastPlace.save(place)
        if place.name == Place.unnamed {
            Task {
                guard let name = await Place.lookUpName(of: place.spot), target?.id == place.id else { return }
                target?.name = name
                if let target { LastPlace.save(target) }
            }
        }
        keepAlive.start()
        let previous = task
        previous?.cancel()
        if phase != .on { phase = .working("Connecting") }
        task = Task {
            await previous?.value
            await hold(place)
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

    func tryNow() { pausing?.cancel() }

    /// Keeps sending the spot, and keeps trying when something is in the way.
    private func hold(_ place: Place) async {
        guard !Task.isCancelled else { return }
        isHolding = true
        defer { isHolding = false }
        let began = Date()
        var worked = phase == .on
        var failures = 0
        var hadProblem = false
        var hasOpenedClash = false
        while !Task.isCancelled {
            do {
                if link == nil { link = try await connect() }
                guard !Task.isCancelled, let link else { return }
                try await run { try link.set(place.spot) }
                guard !Task.isCancelled else { return }
                if hadProblem, !isOpen {
                    keepAlive.notify("Fake location is on", "Your iPhone is at \(target?.name ?? place.name).")
                }
                hadProblem = false
                worked = true
                failures = 0
                phase = .on
                await pause(Self.resend)
            } catch {
                closeLink()
                guard !Task.isCancelled else { return }
                let problem = await explain(error)
                guard !Task.isCancelled else { return }
                failures += 1
                if problem == .pairing {
                    phase = .failed(problem)
                    if worked { keepAlive.notify("Your real location is showing", problem.title) }
                    keepAlive.stop()
                    return
                }
                // A connection that was opened early can have gone stale, so open a new one straight away.
                if failures == 1, case .lost = error as? LinkError, problem != .clashOff { continue }
                if worked, failures < Self.triesBeforeWarning {
                    phase = .working("Reconnecting")
                } else {
                    phase = .failed(problem)
                    hadProblem = true
                }
                if worked, failures == Self.triesBeforeWarning {
                    keepAlive.notify("Your real location is showing", "\(problem.title). \(problem.detail)")
                }
                if !worked, Date().timeIntervalSince(began) > Self.patience {
                    keepAlive.stop()
                    return
                }
                if problem == .clashOff, !worked, !hasOpenedClash, isOpen {
                    hasOpenedClash = true
                    ClashMi.turnOn()
                }
                await pause(Self.retry)
            }
        }
    }

    /// Waits, unless `tryNow` or a cancel cuts it short.
    private func pause(_ length: Duration) async {
        let wait = Task { _ = try? await Task.sleep(for: length) }
        pausing = wait
        await withTaskCancellationHandler { await wait.value } onCancel: { wait.cancel() }
    }

    // MARK: Connecting

    private func connect() async throws -> PhoneLink {
        #if DEBUG
        if let demo = Demo.current { return try demo.link() }
        #endif
        guard let pairing = try? Data(contentsOf: Self.pairingURL) else { throw Problem.pairing }
        let isOn = await loopbackWorks()
        isClashOn = isOn
        guard isOn else { throw Problem.clashOff }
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
            say("Downloading Apple's files")
            try await saveFiles()
        } catch LinkError.image(let detail) {
            // An iOS update can need newer files. Once is enough to find out.
            guard !hasRefreshedFiles, network == .wifi else { throw LinkError.image(detail) }
            hasRefreshedFiles = true
            say("Downloading Apple's files")
            try await saveFiles()
        }
        say("Getting your iPhone ready")
        return try await run(attempt)
    }

    private func say(_ what: String) {
        if target != nil { phase = .working(what) }
    }

    private func explain(_ error: Error) async -> Problem {
        if let problem = error as? Problem { return problem }
        switch error as? LinkError {
        case .pairing: return .pairing
        case .image(let detail): return .image(detail)
        case .unreachable, .lost:
            let isOn = await loopbackWorks()
            isClashOn = isOn
            if !isOn { return .clashOff }
            if network == .mobileData { return .mobileData }
            if case .lost(let detail) = error as? LinkError { return .broke(detail) }
            return .noAnswer
        case .imageNeeded, nil: return .offline
        }
    }

    private func closeLink() {
        guard let link else { return }
        self.link = nil
        queue.async { link.close() }
    }

    private func loopbackWorks() async -> Bool {
        await withCheckedContinuation { continuation in
            probeQueue.async { continuation.resume(returning: Loopback.isWorking()) }
        }
    }

    private func run<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }

    #if DEBUG
    func show(_ demo: Demo) {
        isPaired = demo != .setup
        isClashOn = demo == .ready
        network = .wifi
        files = demo == .setup ? .downloading : .saved
        isConnected = demo == .ready
        switch demo {
        case .setup, .checks, .ready: break
        case .on, .recover: move(to: Demo.place)
        case .failed:
            target = Demo.place
            phase = .failed(.clashOff)
        }
    }
    #endif
}

#if DEBUG
/// Stand-ins for the simulator, which has no developer connection. Run with `-demo on`.
enum Demo: String {
    case setup, checks, ready, on, failed
    /// Goes through a move that is blocked at first, then works, then drops and comes back.
    case recover

    static let place = Place(name: "Santa Cruz Wharf", spot: Spot(latitude: 36.9583, longitude: -122.0173))
    static let saved = [
        place,
        Place(name: "Home", spot: Spot(latitude: 37.3382, longitude: -121.8863)),
        Place(name: "Golden Gate Park", spot: Spot(latitude: 37.7694, longitude: -122.4862)),
    ]
    static var current: Demo? { UserDefaults.standard.string(forKey: "demo").flatMap(Demo.init) }

    private final class FakeLink: PhoneLink {
        var setsLeft: Int
        init(setsLeft: Int = .max) { self.setsLeft = setsLeft }

        func set(_ spot: Spot) throws {
            guard setsLeft > 0 else { throw LinkError.lost("demo") }
            setsLeft -= 1
        }
        func clear() throws {}
        func close() {}
    }

    private static var tries = 0
    private static var log: [String] = []

    func link() throws -> PhoneLink {
        guard self == .recover else { return FakeLink() }
        Self.tries += 1
        switch Self.tries {
        case 1: throw Problem.clashOff
        case 2: return FakeLink(setsLeft: 1)
        case 3, 4, 5: throw Problem.noAnswer
        default: return FakeLink()
        }
    }

    /// The build reads this back to check the steps.
    static func record(_ phase: Engine.Phase) {
        guard current == .recover else { return }
        log.append(phase == .on ? "on" : "\(phase)")
        try? log.joined(separator: "\n").write(
            to: .documentsDirectory.appending(path: "phases.txt"), atomically: true, encoding: .utf8)
    }
}
#endif
