import Foundation
import Network
import Darwin

/// Automatic ECUT Campus Intranet vs Off-Campus aTrust WebVPN detector.
/// Probes ECUT 172.20.130.13 over TCP/HTTP without requiring location permissions.
final class NetworkAutoDetector: @unchecked Sendable {
    struct ProbeResult: Sendable {
        let route: NetworkRoute
        let isCampusReachable: Bool
        let detail: String
    }

    private static let campusHosts: [(String, UInt16)] = [
        ("172.20.130.13", 80),
        ("172.20.130.13", 443)
    ]

    private static let campusHttpUrls: [String] = [
        "http://172.20.130.13/jwglxt/xtgl/login_slogin.html"
    ]

    private static let probeTimeoutSeconds: TimeInterval = 0.85

    private var monitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.ecuttoolkit.network.monitor")
    private var lastIsCellularOnly = false

    func startMonitoring(onNetworkChanged: @escaping @Sendable () -> Void) {
        stopMonitoring()
        let pathMonitor = NWPathMonitor()
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let isCellularOnly = path.usesInterfaceType(.cellular) &&
                !path.usesInterfaceType(.wifi) &&
                !path.usesInterfaceType(.wiredEthernet)
            self?.lastIsCellularOnly = isCellularOnly
            if path.status == .satisfied {
                onNetworkChanged()
            }
        }
        monitor = pathMonitor
        pathMonitor.start(queue: monitorQueue)
    }

    func stopMonitoring() {
        monitor?.cancel()
        monitor = nil
    }

    func probeNetworkRoute() async -> ProbeResult {
        let iface = inspectNetworkInterfaces()
        let local172 = iface.campus172Ip

        // Fast-path: pure cellular connection without campus 172 IP cannot reach 172.20.130.13 directly
        if (lastIsCellularOnly || iface.isCellularOnly) && local172 == nil {
            return ProbeResult(
                route: .atrustWebVpn,
                isCampusReachable: false,
                detail: "当前为移动流量 → aTrust VPN"
            )
        }

        // 1. Concurrent TCP probe on 172.20.130.13:80 & 443
        let tcpMatchedPort: UInt16? = await withTaskGroup(of: UInt16?.self) { group in
            for (host, port) in Self.campusHosts {
                group.addTask {
                    let ok = await self.isTcpReachable(host: host, port: port, timeout: Self.probeTimeoutSeconds)
                    return ok ? port : nil
                }
            }
            for await matched in group {
                if let port = matched {
                    group.cancelAll()
                    return port
                }
            }
            return nil
        }

        if let port = tcpMatchedPort {
            let ipTag = local172.map { " · 本机 \($0)" } ?? ""
            return ProbeResult(
                route: .campusEhall,
                isCampusReachable: true,
                detail: "已探测 172.20.130.13:\(port) 可直连\(ipTag) → 校内网"
            )
        }

        // 2. HTTP HEAD fallback probe (single fast check)
        for urlStr in Self.campusHttpUrls {
            if await isHttpReachable(urlString: urlStr, timeout: Self.probeTimeoutSeconds) {
                return ProbeResult(
                    route: .campusEhall,
                    isCampusReachable: true,
                    detail: "已探测 172.20.130.13 教务可直连 → 校内网"
                )
            }
        }

        // 3. Off-campus fallback -> aTrust WebVPN
        let reason = lastIsCellularOnly
            ? "当前为移动流量且 172.20.130.13 不可达 → aTrust VPN"
            : "172.20.130.13 不可达（非校园内网）→ aTrust VPN"

        return ProbeResult(
            route: .atrustWebVpn,
            isCampusReachable: false,
            detail: reason
        )
    }

    private func isTcpReachable(host: String, port: UInt16, timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { continuation in
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                continuation.resume(returning: false)
                return
            }
            let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let stateLock = NSLock()
            var resumed = false

            let finish: @Sendable (Bool) -> Void = { success in
                stateLock.lock()
                defer { stateLock.unlock() }
                guard !resumed else { return }
                resumed = true
                connection.cancel()
                continuation.resume(returning: success)
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(true)
                case .failed, .cancelled:
                    finish(false)
                default:
                    break
                }
            }

            connection.start(queue: monitorQueue)
            monitorQueue.asyncAfter(deadline: .now() + timeout) {
                finish(false)
            }
        }
    }

    private func isHttpReachable(urlString: String, timeout: TimeInterval) async -> Bool {
        guard let url = URL(string: urlString) else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = timeout
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse {
                return (200...499).contains(http.statusCode)
            }
            return false
        } catch {
            return false
        }
    }

    private func inspectNetworkInterfaces() -> (campus172Ip: String?, isCellularOnly: Bool) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return (nil, false) }
        defer { freeifaddrs(ifaddr) }

        var campus172: String?
        var hasWifiOrWiredOrVpn = false
        var hasCellular = false

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, !isLoopback, let addr = ptr.pointee.ifa_addr else { continue }
            guard addr.pointee.sa_family == UInt8(AF_INET) else { continue }

            let name = String(cString: ptr.pointee.ifa_name)
            if name.hasPrefix("pdp_ip") {
                hasCellular = true
            } else if name.hasPrefix("en") || name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("bridge") {
                hasWifiOrWiredOrVpn = true
            }

            if campus172 == nil {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let result = getnameinfo(
                    addr,
                    socklen_t(addr.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                if result == 0, let ip = String(validatingUTF8: hostname) {
                    let parts = ip.split(separator: ".")
                    if parts.count == 4, parts[0] == "172", let second = Int(parts[1]), (16...31).contains(second) {
                        campus172 = ip
                    }
                }
            }
        }
        return (campus172, hasCellular && !hasWifiOrWiredOrVpn)
    }
}
