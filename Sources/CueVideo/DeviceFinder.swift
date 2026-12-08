import Foundation
import Darwin

/// Finds the cameras on this Mac's network, so a church's assistant (or a person in Setup)
/// never has to look up an IP address. Two passes, run together:
///
/// - Canon PTZ cameras: Canon's HTTP control page (/-wvhttp-01-/info.cgi) on every address on
///   each local /24.
/// - Everything that announces itself: Bonjour for NDI sources (PTZOptics, BirdDog and most
///   NDI cameras) and web pages, with each one's address.
///
/// Nothing is changed: the result is a list for update_config.
enum DeviceFinder {
    struct Found: Hashable { var kind: String; var name: String; var host: String }

    static func find(seconds: Double = 3, _ done: @escaping ([Found], [String]) -> Void) {
        let nets = localNetworks()
        var found = Set<Found>()
        let lock = NSLock()
        let add: (Found) -> Void = { f in lock.lock(); found.insert(f); lock.unlock() }
        let group = DispatchGroup()

        let session = URLSession(configuration: { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = seconds - 0.5; return c }())
        for host in nets.flatMap(hosts(in:)) {
            guard let url = URL(string: "http://\(host)/-wvhttp-01-/info.cgi") else { continue }
            group.enter()
            session.dataTask(with: url) { data, resp, _ in
                defer { group.leave() }
                guard (resp as? HTTPURLResponse)?.statusCode == 200, let text = data.flatMap({ String(data: $0, encoding: .utf8) }),
                      text.contains("c.1.") || text.contains("s.") else { return }
                add(Found(kind: "Canon PTZ camera (proto canonXC)", name: canonName(text) ?? "Canon camera", host: host))
            }.resume()
        }

        group.enter()
        DispatchQueue.main.async {
            let b = Bonjour(types: ["_ndi._tcp.", "_http._tcp."])
            b.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { b.stop(); b.results.forEach(add); group.leave() }
        }

        group.notify(queue: .main) {
            let order = ["Canon", "NDI", "Web"]
            let list = found.sorted { a, b in
                let ia = order.firstIndex { a.kind.hasPrefix($0) } ?? 9, ib = order.firstIndex { b.kind.hasPrefix($0) } ?? 9
                return ia != ib ? ia < ib : a.host.compare(b.host, options: .numeric) == .orderedAscending
            }
            done(list, nets.map { "\($0).0/24" })
        }
    }

    /// The first three octets of each IPv4 network this Mac is on (en*, bridge*, not loopback).
    static func localNetworks() -> [String] {
        var nets: [String] = []
        var ifa: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifa) == 0, let first = ifa else { return [] }
        defer { freeifaddrs(ifa) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let i = p.pointee
            guard let sa = i.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET), (i.ifa_flags & UInt32(IFF_LOOPBACK)) == 0,
                  (i.ifa_flags & UInt32(IFF_UP)) != 0 else { continue }
            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { s in
                var a = s.pointee.sin_addr
                inet_ntop(AF_INET, &a, &buf, socklen_t(INET_ADDRSTRLEN))
            }
            let ip = String(cString: buf)
            guard !ip.hasPrefix("169.254.") else { continue }
            let net = ip.split(separator: ".").prefix(3).joined(separator: ".")
            if !nets.contains(net) { nets.append(net) }
        }
        return nets
    }

    private static func hosts(in net: String) -> [String] { (1...254).map { "\(net).\($0)" } }

    private static func canonName(_ text: String) -> String? {
        for key in ["c.1.name.utf8=", "s.hardware=", "s.product="] {
            if let line = text.split(separator: "\n").first(where: { $0.hasPrefix(key) }) {
                let v = line.dropFirst(key.count).trimmingCharacters(in: .whitespaces)
                if !v.isEmpty { return v }
            }
        }
        return nil
    }

}

/// Bonjour browsing with each service resolved to its IPv4 address.
private final class Bonjour: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    let types: [String]
    private var browsers: [NetServiceBrowser] = []
    private var services: [NetService] = []
    private(set) var results: [DeviceFinder.Found] = []

    init(types: [String]) { self.types = types }

    func start() {
        for t in types {
            let b = NetServiceBrowser(); b.delegate = self
            b.searchForServices(ofType: t, inDomain: "local.")
            browsers.append(b)
        }
    }

    func stop() { browsers.forEach { $0.stop() }; services.forEach { $0.stop() } }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service); service.delegate = self; service.resolve(withTimeout: 2)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard let ip = sender.addresses?.compactMap(Self.ipv4).first else { return }
        let kind: String
        switch sender.type {
        case "_ndi._tcp.": kind = "NDI source (use the name for ndi fields; a PTZ camera here usually takes proto sonyUDP or rawTCP)"
        default: kind = "Web page (a camera, converter or other device with a control page)"
        }
        results.append(.init(kind: kind, name: sender.name, host: ip))
    }

    private static func ipv4(_ data: Data) -> String? {
        data.withUnsafeBytes { raw -> String? in
            guard let sa = raw.baseAddress?.assumingMemoryBound(to: sockaddr.self), sa.pointee.sa_family == UInt8(AF_INET) else { return nil }
            var a = raw.baseAddress!.assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &a, &buf, socklen_t(INET_ADDRSTRLEN))
            let s = String(cString: buf)
            return (s.hasPrefix("169.254.") || s.hasPrefix("127.")) ? nil : s
        }
    }
}
