import Foundation
import Network
import Darwin

// MARK: - Models

struct IPResult: Identifiable, Sendable, Codable {
    var id = UUID()
    var ip: String
    var colo: String
    var latencyMs: Double
    var minLatencyMs: Double
    var jitterMs: Double
    var lossPercent: Double
    var tlsMs: Double? = nil
    var speedMBps: Double? = nil
    var sniStatus: Int? = nil
}

enum ScanMode: String, CaseIterable {
    case quick = "快速扫描"
    case full = "高覆盖"
    case custom = "指定目标"
}

/// All user-configurable scan options, mirroring the desktop toolkit's panel.
struct ScanConfig {
    var mode: ScanMode = .quick
    var samplesPerRange: Int = 20      // quick mode: random IPs per official CIDR
    var port: Int = 443
    var timeoutMs: Int = 600           // per TCP probe timeout
    var probesPerIP: Int = 5           // TCP probes per IP, for jitter/loss
    var concurrency: Int = 60
    var lossCapPercent: Int = 20       // filter out above this loss
    var latencyCapMs: Int = 0          // 0 = unlimited
    var domainValidation: Bool = true
    var domain: String = "rncdn.10jqka.de5.net"
    var validationPath: String = "/"
    var validationCandidates: Int = 100
    var speedCandidates: Int = 10
    var speedDataMB: Int = 20
    var speedDurationSec: Int = 12
    var speedConcurrency: Int = 1
    var customTargets: String = "" // mode=.custom: user-specified IPs/domains, one per line
}


// MARK: - Custom targets (user-specified IPs/domains)

/// Tolerates pasted URLs: https://example.com/path, example.com:443.
func cleanTarget(_ raw: String) -> String {
    var t = raw.trimmingCharacters(in: .whitespaces)
    if let range = t.range(of: "://") {
        t = String(t[range.upperBound...])
    }
    if let idx = t.firstIndex(where: { "/?#".contains($0) }) {
        t = String(t[..<idx])
    }
    if t.filter({ $0 == ":" }).count == 1, let colon = t.firstIndex(of: ":") {
        t = String(t[..<colon])
    }
    return t.trimmingCharacters(in: .whitespaces)
}

func parseTargets(_ text: String) -> [String] {
    let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",，;；"))
    return text.components(separatedBy: separators)
        .map(cleanTarget)
        .filter { !$0.isEmpty && !$0.hasPrefix("#") }
}

func isIPAddress(_ s: String) -> Bool {
    var addr4 = in_addr()
    var addr6 = in6_addr()
    return inet_pton(AF_INET, s, &addr4) == 1 || inet_pton(AF_INET6, s, &addr6) == 1
}

func resolveDomain(_ domain: String) -> [String] {
    var hints = addrinfo()
    hints.ai_family = AF_UNSPEC
    hints.ai_socktype = SOCK_STREAM
    var result: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(domain, nil, &hints, &result) == 0, let first = result else {
        return []
    }
    defer { freeaddrinfo(result) }
    var ips: [String] = []
    var ptr: UnsafeMutablePointer<addrinfo>? = first
    while let ai = ptr {
        if let sa = ai.pointee.ai_addr {
            var host = [CChar](repeating: 0, count: 1025)
            if getnameinfo(sa, ai.pointee.ai_addrlen, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: host)
                if !ips.contains(ip) { ips.append(ip) }
            }
        }
        ptr = ai.pointee.ai_next
    }
    return ips
}

func resolveTargets(_ targets: [String]) -> (ips: [String], unresolved: [String]) {
    var seen = Set<String>()
    var ips: [String] = []
    var unresolved: [String] = []
    for t in targets {
        if isIPAddress(t) {
            if !seen.contains(t) { seen.insert(t); ips.append(t) }
            continue
        }
        let resolved = resolveDomain(t)
        if resolved.isEmpty {
            unresolved.append(t)
            continue
        }
        for ip in resolved where !seen.contains(ip) {
            seen.insert(ip)
            ips.append(ip)
        }
    }
    return (ips, unresolved)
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
/// Different every run. Mirrors cf-opt-ip quick mode / iSH script.
func sampleQuick(cidrs: [String], perCIDR: Int) -> [String] {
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
func tcpLatency(ip: String, port: Int, timeout: TimeInterval) async -> Double? {
    await withCheckedContinuation { continuation in
        let queue = DispatchQueue(label: "cf.tcp-probe")
        let conn = NWConnection(host: NWEndpoint.Host(ip),
                                port: NWEndpoint.Port(rawValue: UInt16(clamping: port))!,
                                using: .tcp)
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

/// One TLS HTTP request to `ip`:port with the given SNI, returning the raw response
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

    init(ip: String, port: Int, sni: String, maxBytes: Int) {
        let tlsOptions = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tlsOptions.securityProtocolOptions, sni)
        let tcpOptions = NWProtocolTCP.Options()
        let params = NWParameters(tls: tlsOptions, tcp: tcpOptions)
        self.conn = NWConnection(host: NWEndpoint.Host(ip),
                                 port: NWEndpoint.Port(rawValue: UInt16(clamping: port))!,
                                 using: params)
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
func httpsGet(ip: String, port: Int, sni: String, host: String, path: String, timeout: TimeInterval = 5) async -> (status: Int, body: Data, handshakeMs: Double?)? {
    let request = "GET \(path) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\nUser-Agent: cf-opt-ip-ios\r\n\r\n"
    let req = TLSRequest(ip: ip, port: port, sni: sni, maxBytes: 256 * 1024)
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
func downloadSpeed(ip: String, port: Int, bytes: Int, timeout: TimeInterval) async -> Double? {
    let path = "/__down?bytes=\(bytes)"
    let request = "GET \(path) HTTP/1.1\r\nHost: speed.cloudflare.com\r\nConnection: close\r\nUser-Agent: cf-opt-ip-ios\r\n\r\n"
    let req = TLSRequest(ip: ip, port: port, sni: "speed.cloudflare.com", maxBytes: bytes + 65536)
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

/// Probe one IP: `probesPerIP` TCP connects to the port for latency/jitter/loss,
/// then a TLS handshake test (SNI speed.cloudflare.com) that also fetches colo.
/// Nil if loss/latency caps are exceeded or the TLS handshake fails — an IP where
/// TLS does not work is useless for a VLESS+WS+TLS node even if bare TCP connects.
func probe(ip: String, config: ScanConfig) async -> IPResult? {
    let custom = config.mode == .custom
    let timeout = Double(config.timeoutMs) / 1000.0
    let allowedFailures = Int(Double(config.lossCapPercent) / 100.0 * Double(config.probesPerIP))
    var latencies: [Double] = []
    var failures = 0
    for _ in 0..<max(1, config.probesPerIP) {
        if let lat = await tcpLatency(ip: ip, port: config.port, timeout: timeout) {
            latencies.append(lat)
        } else {
            failures += 1
            if !custom && failures > allowedFailures { return nil }
        }
    }
    if latencies.isEmpty { return nil }
    let loss = Double(failures) / Double(max(1, config.probesPerIP)) * 100
    let avg = latencies.reduce(0, +) / Double(latencies.count)
    if !custom && config.latencyCapMs > 0 && avg > Double(config.latencyCapMs) { return nil }
    let minLat = latencies.min() ?? avg
    let variance = latencies.reduce(0) { $0 + ($1 - avg) * ($1 - avg) } / Double(latencies.count)
    let jitter = variance.squareRoot()

    // TLS handshake test. Required in scan mode; custom targets are kept
    // even if trace fails, with colo/TLS left blank.
    let resp = await httpsGet(ip: ip, port: config.port, sni: "speed.cloudflare.com",
                              host: "speed.cloudflare.com", path: "/cdn-cgi/trace")
    if resp == nil && !custom {
        return nil
    }
    var colo = ""
    if let resp {
        let text = String(decoding: resp.body, as: UTF8.self)
        for line in text.split(separator: "\n") {
            if line.hasPrefix("colo=") {
                colo = String(line.dropFirst("colo=".count)).trimmingCharacters(in: .whitespaces)
                break
            }
        }
    }
    return IPResult(ip: ip, colo: colo, latencyMs: avg, minLatencyMs: minLat,
                    jitterMs: jitter, lossPercent: loss, tlsMs: resp?.handshakeMs)
}

/// SNI check: does this IP serve `domain` at `path`? Returns the HTTP status, nil on failure.
/// 200/301/302/400 count as pass (a WS node answers 400 to GET /), same as cf-opt-ip.
func sniCheck(ip: String, domain: String, path: String, port: Int) async -> Int? {
    let resp = await httpsGet(ip: ip, port: port, sni: domain, host: domain, path: path)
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

private struct SavedResult: Codable {
    var date: Date
    var candidateCount: Int
    var qualifiedCount: Int
    var results: [IPResult]
}

@MainActor
final class Optimizer: ObservableObject {
    @Published var isRunning = false
    @Published var statusText = ""
    @Published var stageText = ""
    @Published var progress: Double? = nil
    @Published var results: [IPResult] = []
    @Published var best: IPResult? = nil
    @Published var errorText: String? = nil
    @Published var candidateCount = 0
    @Published var qualifiedCount = 0
    @Published var lowestLatencyMs: Double? = nil
    @Published var bestSpeedMBps: Double? = nil
    @Published var lastSavedDate: Date? = nil

    private var task: Task<Void, Never>? = nil
    private let saveKey = "cf-opt-ip-last-result-v1"

    func start(config: ScanConfig) {
        task?.cancel()
        task = Task { await run(config: config) }
    }

    func stop() {
        task?.cancel()
        isRunning = false
        stageText = ""
        progress = nil
        statusText = "已停止"
    }

    func loadLastResult() {
        guard results.isEmpty,
              let data = UserDefaults.standard.data(forKey: saveKey),
              let saved = try? JSONDecoder().decode(SavedResult.self, from: data),
              !saved.results.isEmpty else { return }
        results = saved.results
        best = saved.results.first
        candidateCount = saved.candidateCount
        qualifiedCount = saved.qualifiedCount
        lowestLatencyMs = saved.results.map { $0.latencyMs }.min()
        bestSpeedMBps = saved.results.compactMap { $0.speedMBps }.max()
        lastSavedDate = saved.date
        statusText = "上次结果"
    }

    private func saveLastResult() {
        let saved = SavedResult(date: Date(), candidateCount: candidateCount,
                                qualifiedCount: qualifiedCount, results: results)
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: saveKey)
            lastSavedDate = saved.date
        }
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

    private func run(config: ScanConfig) async {
        isRunning = true
        results = []
        best = nil
        errorText = nil
        candidateCount = 0
        qualifiedCount = 0
        lowestLatencyMs = nil
        bestSpeedMBps = nil
        progress = nil
        defer {
            isRunning = false
            progress = nil
        }

        let ips: [String]
        if config.mode == .custom {
            stageText = "解析目标"
            statusText = "解析指定 IP / 域名…"
            let targets = parseTargets(config.customTargets)
            if targets.isEmpty {
                errorText = "先填入指定 IP 或域名（每行一个）"
                statusText = ""
                stageText = ""
                return
            }
            let resolved = await Task.detached { resolveTargets(targets) }.value
            if Task.isCancelled { return }
            if resolved.ips.isEmpty {
                errorText = "指定目标无法解析：\(resolved.unresolved.joined(separator: "、"))"
                statusText = ""
                stageText = ""
                return
            }
            ips = resolved.ips
        } else {
            stageText = "官方网段"
            statusText = "同步 Cloudflare 官方 IP 段…"
            let cidrs: [String]
            do {
                cidrs = try await fetchCIDRs()
            } catch {
                if !Task.isCancelled {
                    errorText = "获取 IP 段失败：\(error.localizedDescription)"
                    statusText = ""
                    stageText = ""
                }
                return
            }
            if Task.isCancelled { return }
            ips = config.mode == .quick
                ? sampleQuick(cidrs: cidrs, perCIDR: config.samplesPerRange)
                : sampleFull(cidrs: cidrs)
        }
        candidateCount = ips.count

        stageText = "延迟测试"
        statusText = "待测 \(ips.count) 个 IP，测延迟中…"
        progress = 0
        let counter = Counter()
        let total = ips.count
        let probedOptional: [IPResult?] = await mapConcurrent(ips, limit: max(1, config.concurrency)) { ip in
            let r = await probe(ip: ip, config: config)
            let done = counter.increment()
            if done % 10 == 0 || done == total {
                await MainActor.run {
                    self.statusText = "测延迟 \(done)/\(total)…"
                    self.progress = total > 0 ? Double(done) / Double(total) : nil
                }
            }
            return r
        }
        if Task.isCancelled { return }

        // No colo/region filtering: latency and speed are measured from this
        // network, so ranking already accounts for distance and routing.
        var candidates = probedOptional.compactMap { $0 }
        candidates.sort { $0.latencyMs < $1.latencyMs }
        qualifiedCount = candidates.count
        lowestLatencyMs = candidates.first?.latencyMs

        if candidates.isEmpty {
            errorText = config.mode == .custom
                ? "指定目标都连不上（TCP 探测全部失败），检查 IP/域名和探测端口"
                : "没有可用 IP，放宽丢包/延迟上限或换个网络再试"
            statusText = ""
            stageText = ""
            return
        }

        let trimmedDomain = config.domain.trimmingCharacters(in: .whitespaces)
        var validated: [IPResult] = []
        if config.domainValidation && !trimmedDomain.isEmpty {
            stageText = "域名验证"
            statusText = "验证域名 \(trimmedDomain)…"
            progress = nil
            let toCheck = config.mode == .custom
                ? candidates
                : Array(candidates.prefix(max(1, config.validationCandidates)))
            let path = config.validationPath.isEmpty ? "/" : config.validationPath
            let checked: [IPResult] = await mapConcurrent(toCheck, limit: max(1, config.concurrency)) { cand in
                var c = cand
                c.sniStatus = await sniCheck(ip: cand.ip, domain: trimmedDomain, path: path, port: config.port)
                return c
            }
            if Task.isCancelled { return }
            if config.mode == .custom {
                // Custom targets: annotate all, never filter them out.
                validated = checked.sorted { $0.latencyMs < $1.latencyMs }
            } else {
                validated = checked
                    .filter { sniPasses($0.sniStatus) }
                    .sorted { $0.latencyMs < $1.latencyMs }
                validated = Array(validated.prefix(max(1, config.speedCandidates)))
            }
        } else {
            validated = config.mode == .custom
                ? candidates
                : Array(candidates.prefix(max(1, config.speedCandidates)))
        }

        if validated.isEmpty {
            errorText = "没有 IP 能通域名 \(trimmedDomain)，换个域名或稍后再试"
            results = candidates
            statusText = ""
            stageText = ""
            return
        }

        stageText = "下载测速"
        statusText = "测速中…"
        progress = 0
        var final: [IPResult] = []
        let speedBytes = max(1, config.speedDataMB) * 1_000_000
        let speedTimeout = TimeInterval(max(1, config.speedDurationSec))
        await withTaskGroup(of: IPResult.self) { group in
            var index = 0
            func addNext() {
                guard index < validated.count else { return }
                let cand = validated[index]
                index += 1
                group.addTask {
                    var c = cand
                    c.speedMBps = await downloadSpeed(ip: cand.ip, port: config.port,
                                                      bytes: speedBytes, timeout: speedTimeout)
                    return c
                }
            }
            for _ in 0..<min(max(1, config.speedConcurrency), validated.count) { addNext() }
            while let done = await group.next() {
                if Task.isCancelled { group.cancelAll(); break }
                final.append(done)
                results = final.sorted(by: Self.bySpeedThenLatency)
                best = results.first
                bestSpeedMBps = final.compactMap { $0.speedMBps }.max()
                statusText = "测速 \(final.count)/\(validated.count)…"
                progress = Double(final.count) / Double(validated.count)
                addNext()
            }
        }
        if Task.isCancelled { return }

        final.sort(by: Self.bySpeedThenLatency)
        results = final
        best = final.first
        bestSpeedMBps = final.compactMap { $0.speedMBps }.max()
        stageText = "完成"
        statusText = "完成 · \(final.count) 个结果"
        progress = 1
        saveLastResult()
    }

    static func bySpeedThenLatency(_ a: IPResult, _ b: IPResult) -> Bool {
        let sa = a.speedMBps ?? -1
        let sb = b.speedMBps ?? -1
        if sa != sb { return sa > sb }
        return a.latencyMs < b.latencyMs
    }
}
