import Darwin
import Foundation
import Network

/// Works out why the phone can't reach itself, so the app can say what to turn on.
enum Loopback {
    /// Whether the VPN sends a connection to the loopback address back to this phone.
    static func isWorking() -> Bool {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        guard listener >= 0 else { return false }
        defer { Darwin.close(listener) }
        var here = address("0.0.0.0", port: 0)
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withSockaddr(&here) { bind(listener, $0, size) == 0 && listen(listener, 1) == 0 }
        guard bound, withSockaddr(&here, { getsockname(listener, $0, &size) }) == 0 else { return false }

        let caller = socket(AF_INET, SOCK_STREAM, 0)
        guard caller >= 0 else { return false }
        defer { Darwin.close(caller) }
        _ = fcntl(caller, F_SETFL, O_NONBLOCK)
        var there = address(CoreLink.address, port: UInt16(bigEndian: here.sin_port))
        if withSockaddr(&there, { connect(caller, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }) != 0, errno != EINPROGRESS {
            return false
        }
        // Wait on the listening side: it proves the connection came back here and not to someone else.
        var waiting = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
        return poll(&waiting, 1, 1500) == 1
    }

    private static func address(_ host: String, port: UInt16) -> sockaddr_in {
        var result = sockaddr_in()
        result.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        result.sin_family = sa_family_t(AF_INET)
        result.sin_port = port.bigEndian
        inet_pton(AF_INET, host, &result.sin_addr)
        return result
    }

    private static func withSockaddr<T>(_ address: inout sockaddr_in, _ body: (UnsafeMutablePointer<sockaddr>) -> T) -> T {
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1, body)
        }
    }
}

/// Which networks the phone is on. iOS closes the pairing port while mobile data is the only one.
final class NetworkWatch {
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var onlyMobileData = false

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let names = path.availableInterfaces.map(\.type)
            self.lock.withLock { self.onlyMobileData = names.contains(.cellular) && !names.contains(.wifi) }
        }
        monitor.start(queue: DispatchQueue(label: "network-watch"))
    }

    var isOnlyMobileData: Bool { lock.withLock { onlyMobileData } }
}

/// Finds the port the phone's pairing service listens on. It is nearly always the first one here, and Bonjour
/// covers the times when it isn't.
@MainActor
final class PairingPorts: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    static let usual: UInt16 = 49152

    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private var found: [UInt16] = []

    func find() async -> [UInt16] {
        found = []
        browser.delegate = self
        browser.searchForServices(ofType: "_remotepairing._tcp.", inDomain: "local.")
        try? await Task.sleep(for: .seconds(3))
        browser.stop()
        services.forEach { $0.stop() }
        services = []
        return found.filter { $0 != Self.usual }
    }

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        MainActor.assumeIsolated {
            services.append(service)
            service.delegate = self
            service.resolve(withTimeout: 2.5)
        }
    }

    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        MainActor.assumeIsolated {
            if let port = UInt16(exactly: sender.port), port != 0, !found.contains(port) { found.append(port) }
        }
    }
}
