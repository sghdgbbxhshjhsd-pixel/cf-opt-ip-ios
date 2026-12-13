import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var optimizer = Optimizer()
    @State private var config = ScanConfig()
    @State private var copiedBest = false
    @State private var copiedList = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationView {
            Form {
                actionSection
                if optimizer.candidateCount > 0 {
                    summarySection
                }
                if !optimizer.results.isEmpty {
                    resultsSection
                }
                samplingSection
                latencySection
                domainSection
                speedSection
                footerSection
            }
            .navigationTitle("CF优选")
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { inputFocused = false }
                }
            }
            .background(KeyboardDismissOnTap())
            .onAppear { optimizer.loadLastResult() }
        }
    }

    // MARK: - Sections

    private var actionSection: some View {
        Section {
            if optimizer.isRunning {
                Button("停止", role: .destructive) {
                    optimizer.stop()
                }
            } else {
                Button("开始测试") {
                    inputFocused = false
                    copiedBest = false
                    copiedList = false
                    optimizer.start(config: config)
                }
                .font(.headline)
            }
            if optimizer.isRunning || !optimizer.stageText.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        if optimizer.isRunning {
                            ProgressView()
                        }
                        Text(optimizer.stageText.isEmpty ? optimizer.statusText
                             : "\(optimizer.stageText) · \(optimizer.statusText)")
                            .foregroundColor(.secondary)
                            .font(.subheadline)
                    }
                    if let p = optimizer.progress {
                        ProgressView(value: p)
                            .tint(.teal)
                    }
                }
            }
            if let error = optimizer.errorText {
                Text(error).foregroundColor(.red)
            }
            if let date = optimizer.lastSavedDate, !optimizer.isRunning {
                Text("上次结果保存于 \(dateText(date))，点「开始测试」重新扫描。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var summarySection: some View {
        Section("概览") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                statCard(title: "候选 IP", value: "\(optimizer.candidateCount)")
                statCard(title: "延迟合格", value: "\(optimizer.qualifiedCount)")
                statCard(title: "最低延迟",
                         value: optimizer.lowestLatencyMs.map { String(format: "%.1f ms", $0) } ?? "—")
                statCard(title: "最佳速度",
                         value: optimizer.bestSpeedMBps.map { String(format: "%.2f MB/s", $0) } ?? "—")
            }
            .padding(.vertical, 4)
            if let best = optimizer.best {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("最佳 IP").font(.caption).foregroundColor(.secondary)
                        Text(best.ip)
                            .font(.title3.bold())
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button(copiedBest ? "已复制" : "复制 IP") {
                        UIPasteboard.general.string = best.ip
                        copiedBest = true
                    }
                }
            }
        }
    }

    private var resultsSection: some View {
        Section("测速结果（按速度排序）") {
            HStack {
                Button(copiedList ? "已复制" : "复制 CSV") { copyCSV() }
                Spacer()
                Button("复制 IP 列表") { copyTXT() }
            }
            .font(.subheadline)
            ForEach(Array(optimizer.results.enumerated()), id: \.element.id) { index, r in
                resultRow(index: index, r: r)
            }
        }
    }

    private var samplingSection: some View {
        Section {
            Picker("取样模式", selection: $config.mode) {
                ForEach(ScanMode.allCases, id: \.self) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            if config.mode == .quick {
                Stepper("每段抽样：\(config.samplesPerRange) 个",
                        value: $config.samplesPerRange, in: 1...200)
            }
            if config.mode == .custom {
                ZStack(alignment: .topLeading) {
                    if config.customTargets.isEmpty {
                        Text("104.21.87.236\nrncdn.10jqka.de5.net")
                            .foregroundColor(.secondary.opacity(0.55))
                            .font(.system(.body, design: .monospaced))
                            .padding(.top, 8)
                            .padding(.leading, 5)
                    }
                    TextEditor(text: $config.customTargets)
                        .focused($inputFocused)
                        .frame(minHeight: 96)
                        .font(.system(.body, design: .monospaced))
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                }
            }
        } header: {
            Text("取样")
        } footer: {
            switch config.mode {
            case .quick:
                Text("快速扫描：每个官方网段随机抽样，预计约 \(config.samplesPerRange * 15) 个候选（15 段 × 每段 \(config.samplesPerRange)），每次不同。")
            case .full:
                Text("高覆盖：全部官方网段每个 /24 随机取 1 个，约 5956 个候选，耗时较长，建议把每 IP 探测次数调低。")
            case .custom:
                Text("每行一个 IP 或域名（可粘贴链接，会自动清理）。域名先解析成 IP 再逐个测；指定目标全部测速、不按丢包/延迟上限淘汰。测速走 speed.cloudflare.com，指定 IP 需是 Cloudflare 边缘 IP 才能测出速度。")
            }
        }
    }

    private var latencySection: some View {
        Section("延迟测试") {
            HStack {
                Text("探测端口")
                Spacer()
                TextField("443", value: $config.port, format: .number)
                    .focused($inputFocused)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
            }
            Stepper("单次超时：\(config.timeoutMs) ms",
                    value: $config.timeoutMs, in: 100...3000, step: 100)
            Stepper("每 IP 探测：\(config.probesPerIP) 次",
                    value: $config.probesPerIP, in: 1...10)
            Stepper("扫描并发：\(config.concurrency)",
                    value: $config.concurrency, in: 5...200, step: 5)
            Stepper("丢包上限：\(config.lossCapPercent) %",
                    value: $config.lossCapPercent, in: 0...100, step: 5)
            HStack {
                Text("平均延迟上限")
                Spacer()
                TextField("0", value: $config.latencyCapMs, format: .number)
                    .focused($inputFocused)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                Text("ms · 0 不限").foregroundColor(.secondary)
            }
        }
    }

    private var domainSection: some View {
        Section {
            Toggle("启用域名验证", isOn: $config.domainValidation)
            if config.domainValidation {
                HStack {
                    Text("验证域名")
                    Spacer()
                    TextField("example.com", text: $config.domain)
                        .focused($inputFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .multilineTextAlignment(.trailing)
                }
                HStack {
                    Text("验证路径")
                    Spacer()
                    TextField("/", text: $config.validationPath)
                        .focused($inputFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 120)
                }
                Stepper("验证候选：\(config.validationCandidates) 个",
                        value: $config.validationCandidates, in: 10...500, step: 10)
            }
        } header: {
            Text("域名验证")
        } footer: {
            Text("候选 IP 会以该域名作为 SNI/Host 发一次 HTTPS 请求；只有验证通过的 IP 才进入测速与推荐（WS 节点回 400 算通）。")
        }
    }

    private var speedSection: some View {
        Section {
            Stepper("测速候选：\(config.speedCandidates) 个",
                    value: $config.speedCandidates, in: 1...50)
            Stepper("数据量：\(config.speedDataMB) MB",
                    value: $config.speedDataMB, in: 1...100, step: 1)
            Stepper("时长上限：\(config.speedDurationSec) s",
                    value: $config.speedDurationSec, in: 3...60)
            Stepper("测速并发：\(config.speedConcurrency)",
                    value: $config.speedConcurrency, in: 1...5)
        } header: {
            Text("下载测速")
        } footer: {
            Text("测速 Host 固定为 speed.cloudflare.com；单并发最接近真实单线程速度，并发高会互相抢带宽、结果偏低。")
        }
    }

    private var footerSection: some View {
        Section {
            Text("只连接 Cloudflare 官方网段，不请求第三方站点。每个 IP 先测端口 TCP 延迟，再做 TLS 握手测试（握手不通直接淘汰）。客户端里 SNI 和 Host 保持填域名，IP 只填服务器地址一栏，并保留一个域名直连节点兜底。")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    // MARK: - Pieces

    private func statCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.title3.bold())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func resultRow(index: Int, r: IPResult) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index + 1)")
                .font(.caption.bold())
                .frame(width: 24, height: 24)
                .background(rankColor(index))
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(r.ip).font(.system(.body, design: .monospaced))
                    if !r.colo.isEmpty {
                        Text(r.colo)
                            .font(.caption2.bold())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.15))
                            .clipShape(Capsule())
                    }
                    Spacer()
                    if let s = r.speedMBps {
                        Text(String(format: "%.2f MB/s", s)).font(.body.bold())
                    }
                }
                Text(detailText(r))
                    .font(.caption)
                    .foregroundColor(.secondary)
                if let s = r.speedMBps, let maxSpeed = optimizer.bestSpeedMBps, maxSpeed > 0 {
                    ProgressView(value: min(1, s / maxSpeed))
                        .tint(.teal)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func rankColor(_ index: Int) -> Color {
        switch index {
        case 0: return .orange
        case 1: return .gray
        case 2: return Color(red: 0.8, green: 0.5, blue: 0.2)
        default: return Color.secondary.opacity(0.5)
        }
    }

    private func detailText(_ r: IPResult) -> String {
        var parts: [String] = []
        parts.append(String(format: "延迟 %.1f ms（最低 %.1f）", r.latencyMs, r.minLatencyMs))
        parts.append(String(format: "抖动 %.1f", r.jitterMs))
        parts.append(String(format: "丢包 %.0f%%", r.lossPercent))
        if let t = r.tlsMs {
            parts.append(String(format: "TLS %.0f ms", t))
        }
        if let status = r.sniStatus {
            parts.append(sniPasses(status) ? "域名 ✓" : "域名 \(status)")
        }
        return parts.joined(separator: " · ")
    }

    private func dateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }

    private func copyCSV() {
        func fmt(_ v: Double) -> String { String(format: "%.2f", v) }
        var lines = ["排名,IP,机房,平均延迟ms,最低延迟ms,抖动ms,丢包%,TLSms,下载速度MB/s,域名验证"]
        for (i, r) in optimizer.results.enumerated() {
            lines.append([
                "\(i + 1)", r.ip, r.colo,
                fmt(r.latencyMs), fmt(r.minLatencyMs), fmt(r.jitterMs), fmt(r.lossPercent),
                r.tlsMs.map(fmt) ?? "",
                r.speedMBps.map(fmt) ?? "",
                r.sniStatus.map(String.init) ?? ""
            ].joined(separator: ","))
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        copiedList = true
    }

    private func copyTXT() {
        UIPasteboard.general.string = optimizer.results.map { $0.ip }.joined(separator: "\n")
        copiedList = true
    }
}


/// Tap anywhere outside a text input to dismiss the keyboard, without
/// blocking buttons, steppers, or toggles (cancelsTouchesInView = false).
private struct KeyboardDismissOnTap: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        DispatchQueue.main.async {
            context.coordinator.installIfNeeded(on: view.window)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.installIfNeeded(on: uiView.window)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        if let tap = coordinator.recognizer {
            coordinator.window?.removeGestureRecognizer(tap)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var window: UIWindow?
        var recognizer: UITapGestureRecognizer?

        func installIfNeeded(on window: UIWindow?) {
            guard recognizer == nil, let window else { return }
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
            recognizer = tap
            self.window = window
        }

        @objc func handleTap() {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                            to: nil, from: nil, for: nil)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldReceive touch: UITouch) -> Bool {
            var view = touch.view
            while let v = view {
                if v is UITextField || v is UITextView {
                    return false
                }
                view = v.superview
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
