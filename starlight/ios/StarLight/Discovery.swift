import Foundation

/// Finds WLED controllers on the current Wi-Fi network (they advertise _wled._tcp over Bonjour).
final class WLEDDiscovery: NSObject, ObservableObject, NetServiceBrowserDelegate, NetServiceDelegate {
    struct Found: Identifiable, Hashable {
        var id: String { host }
        var name: String
        var host: String
    }

    @Published var found: [Found] = []
    @Published var searching = false

    private let browser = NetServiceBrowser()
    private var resolving: [NetService] = []

    override init() {
        super.init()
        browser.delegate = self
    }

    func start() {
        stop()
        found = []
        searching = true
        browser.searchForServices(ofType: "_wled._tcp.", inDomain: "local.")
    }

    func stop() {
        browser.stop()
        resolving.forEach { $0.stop() }
        resolving = []
        searching = false
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        service.delegate = self
        resolving.append(service)
        service.resolve(withTimeout: 5)
    }

    func netServiceBrowserDidStopSearch(_ browser: NetServiceBrowser) {
        DispatchQueue.main.async { self.searching = false }
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        let host = Self.ipv4(from: sender.addresses) ?? sender.hostName?.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard let host else { return }
        let item = Found(name: sender.name, host: host)
        DispatchQueue.main.async {
            if !self.found.contains(item) { self.found.append(item) }
        }
    }

    private static func ipv4(from addresses: [Data]?) -> String? {
        for data in addresses ?? [] {
            let ip: String? = data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress, raw.count >= MemoryLayout<sockaddr_in>.size else { return nil }
                let family = base.assumingMemoryBound(to: sockaddr.self).pointee.sa_family
                guard family == sa_family_t(AF_INET) else { return nil }
                var addr = base.assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
                var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
                return String(cString: buffer)
            }
            if let ip { return ip }
        }
        return nil
    }
}
