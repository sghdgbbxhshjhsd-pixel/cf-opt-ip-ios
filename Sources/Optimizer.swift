import Foundation
import Network

// MARK: - Models

struct IPResult: Identifiable, Sendable {
    let id = UUID()
    var ip: String
    var colo: String
    var latencyMs: Double
    var tlsMs: Double? = nil
    var speedMBps: Double? = nil
    var sniStatus: Int? = nil
}

enum ScanMode: String, CaseIterable {
    case quick = "快速"
    case full = "全样本"
}

// MARK: - CIDR sampling (official Cloudflare ranges only, same rules as cf-opt-ip)

func parseCIDR(_ cidr: String) -> (base: UInt32, bits: Int)? {
    let parts = cidr.split(separator: "/")
    guard parts.count == 2, let bits = Int(parts[1]), (0...32).contains(bits) else { return nil }
    let octets = parts[0].split(separator: ".").compactMap { UInt32($0) }
    guard octets.count == 4 else { return nil }
    let raw = (octets[0] << 24) | (octets[1] << 16) | (octets[2] << 8) | octets[3]
    let mask: UInt32 = bits == 0 ? 0 : (UInt32.max << (32 - bits))
    return (raw & mask, bits)
}

func ipString(_ v: UInt32) -> String {
    "\((v >> 24) & 0xFF).\((v >> 16) & 0xFF).\((v >> 8) & 0xFF).\(v & 0xFF)"
}

/// Quick mode: random `perCIDR` IPs from each official CIDR (random /24 + random host).
/// Different every run, about 120 IPs total. Mirrors cf-opt-ip --quick / iSH script.
func sampleQuick(cidrs: [String], perCIDR: Int = 8) -> [String] {
    var result: [String] = []
    var seen = Set<String>()
    for cidr in cidrs {
        guard let (base, bits) = parseCIDR(cidr) else { continue }
        let nSubnets = bits < 24 ? (1 << (24 - bits)) : 1
        let maxHosts = nSubnets * 254
        let k = min(perCIDR, maxHosts)
        var picked = Set<Int>()
        while picked.count < k {
            let idx = Int.random(in: 0..<maxHosts)
            if picked.contains(idx) { continue }
            picked.insert(idx)
            let subnet = idx / 254
            let host = idx % 254 + 1
            let ip = ipString(base &+ (UInt32(subnet) << 8) &+ UInt32(host))
            if !seen.contains(ip) {
                seen.insert(ip)
                result.append(ip)
            }
        }
    }
    return result
}

/// Full mode: one random representative IP per /24 across all official ranges (about 5956).
/// Mirrors cf-opt-ip --full with --sample-mode random.
func sampleFull(cidrs: [String]) -> [String] {
    var result: [String] = []
    var seen = Set<String>()
    for cidr in cidrs {
        guard let (base, bits) = parseCIDR(cidr) else { continue }
        if bits < 24 {
            let nSubnets = 1 << (24 - bits)
            for s in 0..<nSubnets {
                let host = UInt32.random(in: 1...254)
                let ip = ipString(base &+ (UInt32(s) << 8) &+ host)
                if !seen.contains(ip) {
                    seen.insert(ip)
                    result.append(ip)
                }
            }
        } else {
            let count = 1 << (32 - bits)
            let host: UInt32 = count > 2 ? UInt32.random(in: 1...(UInt32(count) - 2)) : 0
            let ip = ipString(base &+ host)
            if !seen.contains(ip) {
                seen.insert(ip)
                result.append(ip)
            }
        }
    }
    return result
}

// MARK: - Networking (Network framework: connect to an IP with a chosen SNI)

/// TCP connect latency in milliseconds, nil on failure or timeout.
func tcpLatency(ip: String, timeout: TimeInterval = 2) async -> Double? {
    await withCheckedContinuation { continuation in
        let queue = DispatchQueue(label: "cf.tcp-probe")
        let conn = NWConnection(host: NWEndpoint.Host(ip), port: NWEndpoint.Port(rawValue: 443)!, using: .tcp)
        let start = Date()
        var resumed = false
        func finish(_ value: Double?) {
            if resumed { return }
            resumed = true
            conn.stateUpdateHandler = nil
            conn.cancel()
            continuation.resume(returning: value)
        }
        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                finish(Date().timeIntervalSince(start) * 1000)
            case .failed, .cancelled:
                finish(nil)
            default:
                break
            }
        }
        conn.start(queue: queue)
        queue.asyncAfter(deadline: .now() + timeout) {
            finish(nil)
        }
    }
}

/// One TLS HTTP request to `ip`:443 with the given SNI, returning the raw response
/// (headers + body) and the TLS handshake time in ms, or nil data on failure.
/// Stops early once `maxBytes` have been received.
final class TLSRequest {
    private let conn: NWConnection
    private let queue = DispatchQueue(label: "cf.tls-request")
    private let maxBytes: Int
    private var buffer = Data()
    private var finished = false
    private var startTime: Date?
    private var handshakeMs: Double?
    private var continuation: CheckedContinuation<(Data?, Double?), Never>?

    init(ip: String, sni: String, maxBytes: Int) {
        let tlsOptions = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tlsOptions.securityProtocolOptions, sni)
        let tcpOptions = NWProtocolTCP.Options()
        let params = NWParameters(tls: tlsOptions, tcp: tcpOptions)
        self.conn = NWConnection(host: NWEndpoint.Host(ip), port: NWEndpoint.Port(rawValue: 443)!, using: params)
        self.maxBytes = maxBytes
    }

    func run(request: String, timeout: TimeInterval) async -> (Data?, Double?) {
        await withCheckedContinuation { cont in
            self.continuation = cont
            self.startTime = Date()
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    // .ready on a TLS connection means the handshake completed.
                    if let start = self.startTime {
                        self.handshakeMs = Date().timeIntervalSince(start) * 1000
                    }
                    self.send(request)
                case .failed, .cancelled:
                    self.finish(self.buffer.isEmpty ? nil : self.buffer)
                default:
                    break
                }
            }
            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                self.finish(self.buffer.isEmpty ? nil : self.buffer)
            }
        }
    }

    private func send(_ request: String) {
        conn.send(content: Data(request.utf8), completion: .contentProcessed { error in
            if error != nil {
                self.finish(nil)
                return
            }
            self.receiveLoop()
        })
    }

    private func receiveLoop() {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
            if let data, !data.isEmpty {
                self.buffer.append(data)
            }
            if error != nil {
                self.finish(self.buffer.isEmpty ? nil : self.buffer)
                return
            }
            if isComplete || self.buffer.count >= self.maxBytes {
                self.finish(self.buffer)
                return
            }
            self.receiveLoop()
        }
    }

    private func finish(_ result: Data?) {
        if finished { return }
        finished = true
        conn.stateUpdateHandler = nil
        conn.cancel()
        continuation?.resume(returning: (result, handshakeMs))
        continuation = nil
    }
}

/// HTTPS GET to `ip` with SNI/Host, returning (status, body, TLS handshake ms) or nil.
func httpsGet(ip: String, sni: String, host: String, path: String, timeout: TimeInterval = 5) async -> (status: Int, body: Data, handshakeMs: Double?)? {
    let request = "GET \(path) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\nUser-Agent: cf-opt-ip-ios\r\n\r\n"
    let req = TLSRequest(ip: ip, sni: sni, maxBytes: 256 * 1024)
    let (raw, handshakeMs) = await req.run(request: request, timeout: timeout)
    guard let raw, !raw.isEmpty, let parsed = parseHTTPResponse(raw) else {
        return nil
    }
    return (parsed.status, parsed.body, handshakeMs)
}

func parseHTTPResponse(_ raw: Data) -> (status: Int, body: Data)? {
    let separator = Data("\r\n\r\n".utf8)
    guard let range = raw.range(of: separator) else { return nil }
    let headerData = raw[..<range.lowerBound]
    let body = Data(raw[range.upperBound...])
    guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
    let firstLine = headerText.split(separator: "\r\n").first.map(String.init) ?? ""
    // e.g. "HTTP/1.1 400 Bad Request"
    let parts = firstLine.split(separator: " ")
    guard parts.count >= 2, let status = Int(parts[1]) else { return nil }
    return (status, body)
}

/// Download speed in MB/s through `ip` (SNI/Host speed.cloudflare.com), nil on failure.
/// Downloads up to `bytes` with a time cap, matching cf-opt-ip's speed test idea
/// (smaller payload than desktop to save phone data).
func downloadSpeed(ip: String, bytes: Int = 10_000_000, timeout: TimeInterval = 15) async -> Double? {
    let path = "/__down?bytes=\(bytes)"
    let request = "GET \(path) HTTP/1.1\r\nHost: speed.cloudflare.com\r\nConnection: close\r\nUser-Agent: cf-opt-ip-ios\r\n\r\n"
    let req = TLSRequest(ip: ip, sni: "speed.cloudflare.com", maxBytes: bytes + 65536)
    let start = Date()
    let (raw, _) = await req.run(request: request, timeout: timeout)
    guard let raw, !raw.isEmpty else {
        return nil
    }
    let elapsed = Date().timeIntervalSince(start)
    guard elapsed > 0, let parsed = parseHTTPResponse(raw), parsed.status == 200 else {
        return nil
    }
    let mb = Double(parsed.body.count) / 1_000_000.0
    return mb / elapsed
}

// MARK: - Probe helpers

/// Probe one IP: TCP connect latency to 443, then a TLS handshake test on 443
/// (SNI speed.cloudflare.com) that also fetches colo from cdn-cgi/trace.
/// Nil if TCP fails or the TLS handshake fails — an IP where TLS to 443 does
/// not work is useless for a VLESS+WS+TLS node even if bare TCP connects.
func probe(ip: String) async -> IPResult? {
    guard let latency = await tcpLatency(ip: ip) else { return nil }
    guard let resp = await httpsGet(ip: ip, sni: "speed.cloudflare.com", host: "speed.cloudflare.com", path: "/cdn-cgi/trace") else {
        return nil
    }
    var colo = ""
    let text = String(decoding: resp.body, as: UTF8.self)
    for line in text.split(separator: "\n") {
        if line.hasPrefix("colo=") {
            colo = String(line.dropFirst("colo=".count)).trimmingCharacters(in: .whitespaces)
            break
        }
    }
    return IPResult(ip: ip, colo: colo, latencyMs: latency, tlsMs: resp.handshakeMs)
}

/// SNI check: does this IP serve `domain`? Returns the HTTP status, nil on failure.
/// 200/301/302/400 count as pass (a WS node answers 400 to GET /), same as cf-opt-ip.
func sniCheck(ip: String, domain: String) async -> Int? {
    let resp = await httpsGet(ip: ip, sni: domain, host: domain, path: "/")
    return resp?.status
}

func sniPasses(_ status: Int?) -> Bool {
    guard let status else { return false }
    return [200, 301, 302, 400].contains(status)
}

// MARK: - Bounded-concurrency async map

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

func mapConcurrent<T, R>(_ items: [T], limit: Int, _ work: @escaping (T) async -> R) async -> [R] {
    var results: [R] = []
    results.reserveCapacity(items.count)
    var index = 0
    await withTaskGroup(of: R.self) { group in
        func addNext() {
            guard index < items.count else { return }
            let item = items[index]
            index += 1
            group.addTask { await work(item) }
        }
        for _ in 0..<min(limit, items.count) { addNext() }
        while let r = await group.next() {
            results.append(r)
            addNext()
        }
    }
    return results
}

// MARK: - Optimizer

@MainActor
final class Optimizer: ObservableObject {
    @Published var isRunning = false
    @Published var statusText = ""
    @Published var results: [IPResult] = []
    @Published var best: IPResult? = nil
    @Published var errorText: String? = nil

    private var task: Task<Void, Never>? = nil

    func start(mode: ScanMode, domain: String) {
        task?.cancel()
        task = Task { await run(mode: mode, domain: domain) }
    }

    func stop() {
        task?.cancel()
        isRunning = false
        statusText = "已停止"
    }

    private func fetchCIDRs() async throws -> [String] {
        let url = URL(string: "https://www.cloudflare.com/ips-v4")!
        let (data, _) = try await URLSession.shared.data(from: url)
        let text = String(decoding: data, as: UTF8.self)
        let cidrs = text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if cidrs.isEmpty {
            throw NSError(domain: "cf-opt-ip", code: 1, userInfo: [NSLocalizedDescriptionKey: "官方 IP 段为空"])
        }
        return cidrs
    }

    private func run(mode: ScanMode, domain: String) async {
        isRunning = true
        results = []
        best = nil
        errorText = nil
        defer { isRunning = false }

        statusText = "获取 Cloudflare 官方 IP 段…"
        let cidrs: [String]
        do {
            cidrs = try await fetchCIDRs()
        } catch {
            if !Task.isCancelled {
                errorText = "获取 IP 段失败：\(error.localizedDescription)"
                statusText = ""
            }
            return
        }
        if Task.isCancelled { return }

        let ips = mode == .quick ? sampleQuick(cidrs: cidrs) : sampleFull(cidrs: cidrs)
        statusText = "待测 \(ips.count) 个 IP，测延迟中…"

        // Probe with bounded concurrency, reporting progress.
        let counter = Counter()
        let total = ips.count
        let probedOptional: [IPResult?] = await mapConcurrent(ips, limit: 50) { ip in
            let r = await probe(ip: ip)
            let done = counter.increment()
            if done % 10 == 0 || done == total {
                await MainActor.run { self.statusText = "测延迟 \(done)/\(total)…" }
            }
            return r
        }
        if Task.isCancelled { return }

        // No colo/region filtering: latency and speed are measured from this
        // network, so ranking already accounts for distance and routing.
        // Filtering would only throw away candidates, especially in quick mode.
        var candidates = probedOptional.compactMap { $0 }
        candidates.sort { $0.latencyMs < $1.latencyMs }

        if candidates.isEmpty {
            errorText = "没有可用 IP，换个网络再试"
            statusText = ""
            return
        }

        let topN = 10
        var validated: [IPResult] = []
        let trimmedDomain = domain.trimmingCharacters(in: .whitespaces)
        if trimmedDomain.isEmpty {
            validated = Array(candidates.prefix(topN))
        } else {
            statusText = "验证域名 \(trimmedDomain)…"
            // Check the lowest-latency 100 candidates in parallel (same cap as cf-opt-ip),
            // then keep the top N passing by latency.
            let toCheck = Array(candidates.prefix(100))
            let checked: [IPResult] = await mapConcurrent(toCheck, limit: 50) { cand in
                var c = cand
                c.sniStatus = await sniCheck(ip: cand.ip, domain: trimmedDomain)
                return c
            }
            if Task.isCancelled { return }
            validated = checked
                .filter { sniPasses($0.sniStatus) }
                .sorted { $0.latencyMs < $1.latencyMs }
            validated = Array(validated.prefix(topN))
        }

        if validated.isEmpty {
            errorText = "没有 IP 能通域名 \(trimmedDomain)，换个域名或稍后再试"
            results = candidates
            statusText = ""
            return
        }

        // Speed test sequentially so tests don't share bandwidth.
        statusText = "测速中…"
        var final: [IPResult] = []
        for (i, var cand) in validated.enumerated() {
            if Task.isCancelled { return }
            statusText = "测速 \(i + 1)/\(validated.count)：\(cand.ip)"
            cand.speedMBps = await downloadSpeed(ip: cand.ip)
            final.append(cand)
            results = final.sorted(by: Self.bySpeedThenLatency)
            best = results.first
        }
        final.sort(by: Self.bySpeedThenLatency)
        results = final
        best = final.first
        statusText = "完成"
    }

    static func bySpeedThenLatency(_ a: IPResult, _ b: IPResult) -> Bool {
        let sa = a.speedMBps ?? -1
        let sb = b.speedMBps ?? -1
        if sa != sb { return sa > sb }
        return a.latencyMs < b.latencyMs
    }
}
