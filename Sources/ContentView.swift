import SwiftUI
import UIKit

// MARK: - Retro palette (classic desktop bevel style, after the user's screenshot)

private enum Retro {
    static let bg = Color(red: 0.831, green: 0.816, blue: 0.784)        // #D4D0C8
    static let card = Color(red: 0.910, green: 0.898, blue: 0.859)
    static let face = Color(red: 0.925, green: 0.914, blue: 0.878)
    static let light = Color.white
    static let midLight = Color(red: 0.878, green: 0.867, blue: 0.831)
    static let shadow = Color(red: 0.502, green: 0.502, blue: 0.502)
    static let darkShadow = Color(red: 0.251, green: 0.251, blue: 0.251)
    static let navy = Color(red: 0, green: 0, blue: 0.502)
    static let green = Color(red: 0.04, green: 0.54, blue: 0.04)
    static let olive = Color(red: 0.54, green: 0.49, blue: 0)
    static let dimText = Color(red: 0.25, green: 0.25, blue: 0.25)
    static let titleStart = Color(red: 0.10, green: 0.23, blue: 0.55)
    static let titleEnd = Color(red: 0.55, green: 0.72, blue: 0.91)
}

/// Two-tone beveled border: raised (light top/left, dark bottom/right)
/// or inset (reversed), like classic desktop windows.
private struct BevelBorder: View {
    var inset: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let outerTL = inset ? Retro.shadow : Retro.light
            let outerBR = inset ? Retro.light : Retro.darkShadow
            let innerTL = inset ? Retro.darkShadow : Retro.midLight
            let innerBR = inset ? Retro.midLight : Retro.shadow
            ZStack {
                line(0.75, 0.75, w - 0.75, 0.75, outerTL)
                line(0.75, 0.75, 0.75, h - 0.75, outerTL)
                line(0.75, h - 0.75, w - 0.75, h - 0.75, outerBR)
                line(w - 0.75, 0.75, w - 0.75, h - 0.75, outerBR)
                line(2.25, 2.25, w - 2.25, 2.25, innerTL)
                line(2.25, 2.25, 2.25, h - 2.25, innerTL)
                line(2.25, h - 2.25, w - 2.25, h - 2.25, innerBR)
                line(w - 2.25, 2.25, w - 2.25, h - 2.25, innerBR)
            }
        }
        .allowsHitTesting(false)
    }

    private func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ color: Color) -> some View {
        Path { p in
            p.move(to: CGPoint(x: x1, y: y1))
            p.addLine(to: CGPoint(x: x2, y: y2))
        }
        .stroke(color, lineWidth: 1.5)
    }
}

private struct RetroCard<Content: View>: View {
    var title: String? = nil
    var icon: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(spacing: 6) {
                    if let icon {
                        Image(systemName: icon).font(.subheadline)
                    }
                    Text(title).font(.headline)
                }
                .foregroundColor(.black)
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Retro.card)
        .overlay(BevelBorder(inset: false))
    }
}

private struct RetroButton: View {
    var title: String
    var icon: String? = nil
    var selected: Bool = false
    var disabled: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                }
                Text(title)
            }
            .font(.subheadline.weight(selected ? .bold : .regular))
            .foregroundColor(disabled ? Retro.shadow : .black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(selected ? Retro.card : Retro.face)
            .overlay(BevelBorder(inset: selected))
            .overlay {
                if selected {
                    Rectangle()
                        .stroke(style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                        .foregroundColor(.black)
                        .padding(5)
                        .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

private struct RetroTabButton: View {
    var icon: String
    var title: String
    var disabled: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.body)
                Text(title).font(.caption)
            }
            .foregroundColor(disabled ? Retro.shadow : .black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(Retro.face)
            .overlay(BevelBorder(inset: false))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

/// Label + [-] [editable value] [+] with beveled buttons and inset value box.
private struct RetroStepper: View {
    var label: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var step: Int = 1
    var unit: String = ""
    var focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.subheadline).foregroundColor(.black)
            Spacer()
            stepButton("minus") { value = max(range.lowerBound, value - step) }
            TextField("", value: Binding(
                get: { value },
                set: { value = min(range.upperBound, max(range.lowerBound, $0)) }
            ), format: .number)
            .focused(focus)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .foregroundColor(.black)
            .frame(width: 54)
            .padding(.vertical, 5)
            .background(Color.white)
            .overlay(BevelBorder(inset: true))
            stepButton("plus") { value = min(range.upperBound, value + step) }
            if !unit.isEmpty {
                Text(unit).font(.caption).foregroundColor(Retro.dimText)
                    .frame(width: 34, alignment: .leading)
            }
        }
    }

    private func stepButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundColor(.black)
                .frame(width: 30, height: 28)
                .background(Retro.face)
                .overlay(BevelBorder(inset: false))
        }
        .buttonStyle(.plain)
    }
}

private struct RetroToggle: View {
    var label: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    Rectangle().fill(Color.white)
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.caption.bold())
                            .foregroundColor(.black)
                    }
                }
                .frame(width: 20, height: 20)
                .overlay(BevelBorder(inset: true))
                Text(label).font(.subheadline).foregroundColor(.black)
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }
}

/// Segmented block progress bar (dark blue blocks on a white inset track).
private struct SegmentedProgress: View {
    var progress: Double

    var body: some View {
        GeometryReader { geo in
            let total = max(1, Int((geo.size.width - 6) / 10))
            let filled = Int((Double(total) * min(1, max(0, progress))).rounded())
            HStack(spacing: 2) {
                ForEach(0..<total, id: \.self) { i in
                    Rectangle()
                        .fill(i < filled ? Retro.navy : Color.clear)
                        .frame(width: 8)
                }
            }
            .padding(3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color.white)
            .overlay(BevelBorder(inset: true))
        }
        .frame(height: 22)
    }
}

/// Black chart with dark-green grid and bright green bars, like the screenshot.
private struct SpeedChart: View {
    var speeds: [Double]

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            let grid = Color(red: 0, green: 0.35, blue: 0)
            var x: CGFloat = 0
            while x <= size.width {
                var p = Path()
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(p, with: .color(grid), lineWidth: 1)
                x += 14
            }
            var y: CGFloat = 0
            while y <= size.height {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(p, with: .color(grid), lineWidth: 1)
                y += 14
            }
            guard let maxV = speeds.max(), maxV > 0, !speeds.isEmpty else { return }
            let slot = size.width / CGFloat(speeds.count)
            for (i, v) in speeds.enumerated() {
                let h = CGFloat(v / maxV) * (size.height - 20)
                let rect = CGRect(x: CGFloat(i) * slot + 4,
                                  y: size.height - h,
                                  width: max(4, slot - 8),
                                  height: h)
                ctx.fill(Path(rect), with: .color(Color(red: 0, green: 0.9, blue: 0)))
            }
        }
        .frame(height: 110)
        .overlay(BevelBorder(inset: true))
    }
}

// MARK: - Main view

struct ContentView: View {
    @StateObject private var optimizer = Optimizer()
    @State private var config = ScanConfig()
    @State private var copiedBest = false
    @State private var copiedList = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            ScrollView {
                VStack(spacing: 12) {
                    statusCard
                    if optimizer.candidateCount > 0 {
                        summaryGrid
                    }
                    if let best = optimizer.best {
                        bestCard(best)
                    }
                    if !optimizer.results.isEmpty {
                        chartCard
                        resultsCard
                    }
                    samplingCard
                    latencyCard
                    domainCard
                    speedCard
                    footerCard
                }
                .padding(12)
            }
            .scrollDismissesKeyboard(.interactively)
            bottomBar
        }
        .background(Retro.bg)
        .preferredColorScheme(.light)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { inputFocused = false }
            }
        }
        .background(KeyboardDismissOnTap())
        .onAppear { optimizer.loadLastResult() }
    }

    // MARK: Title bar / bottom bar

    private var titleBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "bolt.fill")
                .foregroundColor(.black)
                .frame(width: 34, height: 34)
                .background(Retro.face)
                .overlay(BevelBorder(inset: false))
            VStack(alignment: .leading, spacing: 0) {
                Text("CF优选").font(.title3.bold()).foregroundColor(.white)
                Text("Cloudflare 官方网段").font(.caption2).foregroundColor(.white.opacity(0.9))
            }
            Spacer()
            statusBadge
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(LinearGradient(colors: [Retro.titleStart, Retro.titleEnd],
                                   startPoint: .leading, endPoint: .trailing))
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Rectangle()
                .fill(optimizer.isRunning ? Color.yellow
                      : (optimizer.errorText != nil ? Color.red : Color.green))
                .frame(width: 10, height: 10)
                .overlay(Rectangle().stroke(Retro.shadow, lineWidth: 1))
            Text(optimizer.isRunning ? "测试中"
                 : (optimizer.errorText != nil ? "出错" : "运行正常"))
                .font(.caption.bold())
                .foregroundColor(.black)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.white)
        .overlay(BevelBorder(inset: true))
    }

    private var bottomBar: some View {
        HStack(spacing: 6) {
            RetroTabButton(icon: "play.fill", title: "开始测试",
                           disabled: optimizer.isRunning) { startScan() }
            RetroTabButton(icon: "stop.fill", title: "停止",
                           disabled: !optimizer.isRunning) { optimizer.stop() }
            RetroTabButton(icon: "doc.on.doc", title: copiedList ? "已复制" : "复制CSV",
                           disabled: optimizer.results.isEmpty) { copyCSV() }
            RetroTabButton(icon: "list.bullet", title: "复制IP列表",
                           disabled: optimizer.results.isEmpty) { copyTXT() }
        }
        .padding(8)
        .background(Retro.bg)
        .overlay(alignment: .top) {
            Rectangle().fill(Retro.light).frame(height: 1.5)
        }
    }

    private func startScan() {
        inputFocused = false
        copiedBest = false
        copiedList = false
        optimizer.start(config: config)
    }

    // MARK: Cards

    private var statusCard: some View {
        RetroCard(title: "扫描状态", icon: "gauge.with.needle") {
            if optimizer.isRunning || !optimizer.stageText.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "clock").foregroundColor(Retro.dimText)
                    Text(optimizer.stageText.isEmpty ? optimizer.statusText
                         : "\(optimizer.stageText) · \(optimizer.statusText)")
                        .font(.subheadline)
                        .foregroundColor(.black)
                }
            } else if let date = optimizer.lastSavedDate {
                Text("上次结果保存于 \(dateText(date))，点底部「开始测试」重新扫描。")
                    .font(.subheadline)
                    .foregroundColor(Retro.dimText)
            } else {
                Text("尚未测试，配置好后点底部「开始测试」。")
                    .font(.subheadline)
                    .foregroundColor(Retro.dimText)
            }
            if let p = optimizer.progress {
                SegmentedProgress(progress: p)
            }
            if let error = optimizer.errorText {
                Text(error).font(.subheadline).foregroundColor(.red)
            }
        }
    }

    private var summaryGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                            GridItem(.flexible(), spacing: 12)], spacing: 12) {
            statCard(icon: "tray.full", title: "候选 IP",
                     value: "\(optimizer.candidateCount)", color: .black)
            statCard(icon: "checkmark.seal", title: "延迟合格",
                     value: "\(optimizer.qualifiedCount)", color: .black)
            statCard(icon: "arrow.down.circle", title: "最低延迟",
                     value: optimizer.lowestLatencyMs.map { String(format: "%.1f", $0) } ?? "—",
                     unit: "ms", color: Retro.green)
            statCard(icon: "arrow.up.circle", title: "最佳速度",
                     value: optimizer.bestSpeedMBps.map { String(format: "%.2f", $0) } ?? "—",
                     unit: "MB/s", color: Retro.olive)
        }
    }

    private func statCard(icon: String, title: String, value: String,
                          unit: String = "", color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.caption)
                Text(title).font(.subheadline)
            }
            .foregroundColor(.black)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundColor(color)
                if !unit.isEmpty {
                    Text(unit).font(.caption).foregroundColor(Retro.dimText)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Retro.card)
        .overlay(BevelBorder(inset: false))
    }

    private func bestCard(_ best: IPResult) -> some View {
        RetroCard(title: "最佳 IP", icon: "star") {
            HStack(spacing: 10) {
                Text(best.ip)
                    .font(.system(.title3, design: .monospaced).bold())
                    .foregroundColor(.black)
                    .textSelection(.enabled)
                if !best.colo.isEmpty {
                    Text(best.colo)
                        .font(.caption.bold())
                        .foregroundColor(.black)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white)
                        .overlay(BevelBorder(inset: true))
                }
                Spacer()
                RetroButton(title: copiedBest ? "已复制" : "复制 IP", icon: "doc.on.doc") {
                    UIPasteboard.general.string = best.ip
                    copiedBest = true
                }
                .frame(width: 120)
            }
            Text(detailText(best)).font(.caption).foregroundColor(Retro.dimText)
        }
    }

    private var chartCard: some View {
        RetroCard(title: "速度图表", icon: "chart.bar") {
            HStack(spacing: 12) {
                Spacer()
                HStack(spacing: 4) {
                    Rectangle().fill(Color.green).frame(width: 10, height: 10)
                    Text("下载速度").font(.caption).foregroundColor(.black)
                }
            }
            ZStack(alignment: .topLeading) {
                SpeedChart(speeds: optimizer.results.prefix(12).compactMap { $0.speedMBps })
                if let best = optimizer.bestSpeedMBps {
                    Text(String(format: "%.2f MB/s", best))
                        .font(.system(.caption, design: .monospaced).bold())
                        .foregroundColor(Color(red: 0, green: 0.9, blue: 0))
                        .padding(8)
                }
            }
        }
    }

    private var resultsCard: some View {
        RetroCard(title: "测速结果（按速度排序）", icon: "list.number") {
            ForEach(Array(optimizer.results.enumerated()), id: \.element.id) { index, r in
                resultRow(index: index, r: r)
            }
        }
    }

    private func resultRow(index: Int, r: IPResult) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index + 1)")
                .font(.caption.bold())
                .foregroundColor(index == 0 ? .white : .black)
                .frame(width: 26, height: 26)
                .background(index == 0 ? Retro.green : Retro.face)
                .overlay(BevelBorder(inset: false))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(r.ip)
                        .font(.system(.body, design: .monospaced))
                        .foregroundColor(.black)
                    if !r.colo.isEmpty {
                        Text(r.colo)
                            .font(.caption2.bold())
                            .foregroundColor(.black)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.white)
                            .overlay(BevelBorder(inset: true))
                    }
                    Spacer()
                    if let s = r.speedMBps {
                        Text(String(format: "%.2f MB/s", s))
                            .font(.body.bold())
                            .foregroundColor(Retro.green)
                    }
                }
                Text(detailText(r)).font(.caption).foregroundColor(Retro.dimText)
                if let s = r.speedMBps, let maxSpeed = optimizer.bestSpeedMBps, maxSpeed > 0 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.white)
                            Rectangle().fill(Retro.navy)
                                .frame(width: geo.size.width * min(1, s / maxSpeed))
                        }
                        .overlay(BevelBorder(inset: true))
                    }
                    .frame(height: 10)
                }
            }
        }
        .padding(8)
        .background(Retro.face)
        .overlay(BevelBorder(inset: true))
    }

    private var samplingCard: some View {
        RetroCard(title: "取样", icon: "square.grid.3x3") {
            HStack(spacing: 6) {
                ForEach(ScanMode.allCases, id: \.self) { m in
                    RetroButton(title: m.rawValue, selected: config.mode == m) {
                        config.mode = m
                    }
                }
            }
            if config.mode == .quick {
                RetroStepper(label: "每段抽样", value: $config.samplesPerRange,
                             range: 1...200, step: 5, unit: "个", focus: $inputFocused)
            }
            if config.mode == .custom {
                ZStack(alignment: .topLeading) {
                    if config.customTargets.isEmpty {
                        Text("104.21.87.236\nrncdn.10jqka.de5.net")
                            .foregroundColor(Retro.shadow)
                            .font(.system(.body, design: .monospaced))
                            .padding(.top, 8)
                            .padding(.leading, 6)
                    }
                    TextEditor(text: $config.customTargets)
                        .focused($inputFocused)
                        .frame(minHeight: 96)
                        .font(.system(.body, design: .monospaced))
                        .foregroundColor(.black)
                        .scrollContentBackground(.hidden)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                }
                .padding(4)
                .background(Color.white)
                .overlay(BevelBorder(inset: true))
            }
            Text(samplingFooter).font(.caption).foregroundColor(Retro.dimText)
        }
    }

    private var samplingFooter: String {
        switch config.mode {
        case .quick:
            return "快速扫描：每个官方网段随机抽样，预计约 \(config.samplesPerRange * 15) 个候选（15 段 × 每段 \(config.samplesPerRange)），每次不同。"
        case .full:
            return "高覆盖：全部官方网段每个 /24 随机取 1 个，约 5956 个候选，耗时较长，建议把每 IP 探测次数调低。"
        case .custom:
            return "每行一个 IP 或域名（可粘贴链接，会自动清理）。域名先解析成 IP 再逐个测；指定目标全部测速、不按丢包/延迟上限淘汰。测速走 speed.cloudflare.com，指定 IP 需是 Cloudflare 边缘 IP 才能测出速度。"
        }
    }

    private var latencyCard: some View {
        RetroCard(title: "延迟测试", icon: "timer") {
            HStack(spacing: 8) {
                Text("探测端口").font(.subheadline).foregroundColor(.black)
                Spacer()
                TextField("443", value: $config.port, format: .number)
                    .focused($inputFocused)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.black)
                    .frame(width: 80)
                    .padding(.vertical, 5)
                    .background(Color.white)
                    .overlay(BevelBorder(inset: true))
            }
            RetroStepper(label: "单次超时", value: $config.timeoutMs,
                         range: 100...3000, step: 100, unit: "ms", focus: $inputFocused)
            RetroStepper(label: "每 IP 探测", value: $config.probesPerIP,
                         range: 1...10, unit: "次", focus: $inputFocused)
            RetroStepper(label: "扫描并发", value: $config.concurrency,
                         range: 5...200, step: 5, focus: $inputFocused)
            RetroStepper(label: "丢包上限", value: $config.lossCapPercent,
                         range: 0...100, step: 5, unit: "%", focus: $inputFocused)
            HStack(spacing: 8) {
                Text("平均延迟上限").font(.subheadline).foregroundColor(.black)
                Spacer()
                TextField("0", value: $config.latencyCapMs, format: .number)
                    .focused($inputFocused)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.black)
                    .frame(width: 80)
                    .padding(.vertical, 5)
                    .background(Color.white)
                    .overlay(BevelBorder(inset: true))
                Text("ms · 0 不限").font(.caption).foregroundColor(Retro.dimText)
            }
        }
    }

    private var domainCard: some View {
        RetroCard(title: "域名验证", icon: "globe") {
            RetroToggle(label: "启用域名验证", isOn: $config.domainValidation)
            if config.domainValidation {
                HStack(spacing: 8) {
                    Text("验证域名").font(.subheadline).foregroundColor(.black)
                    Spacer()
                    TextField("example.com", text: $config.domain)
                        .focused($inputFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .multilineTextAlignment(.trailing)
                        .foregroundColor(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white)
                        .overlay(BevelBorder(inset: true))
                }
                HStack(spacing: 8) {
                    Text("验证路径").font(.subheadline).foregroundColor(.black)
                    Spacer()
                    TextField("/", text: $config.validationPath)
                        .focused($inputFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .multilineTextAlignment(.trailing)
                        .foregroundColor(.black)
                        .frame(width: 120)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white)
                        .overlay(BevelBorder(inset: true))
                }
                RetroStepper(label: "验证候选", value: $config.validationCandidates,
                             range: 10...500, step: 10, unit: "个", focus: $inputFocused)
            }
            Text("候选 IP 会以该域名作为 SNI/Host 发一次 HTTPS 请求；只有验证通过的 IP 才进入测速与推荐（WS 节点回 400 算通）。")
                .font(.caption).foregroundColor(Retro.dimText)
        }
    }

    private var speedCard: some View {
        RetroCard(title: "下载测速", icon: "arrow.down.to.line") {
            RetroStepper(label: "测速候选", value: $config.speedCandidates,
                         range: 1...50, unit: "个", focus: $inputFocused)
            RetroStepper(label: "数据量", value: $config.speedDataMB,
                         range: 1...100, step: 5, unit: "MB", focus: $inputFocused)
            RetroStepper(label: "时长上限", value: $config.speedDurationSec,
                         range: 3...60, unit: "s", focus: $inputFocused)
            RetroStepper(label: "测速并发", value: $config.speedConcurrency,
                         range: 1...5, focus: $inputFocused)
            Text("测速 Host 固定为 speed.cloudflare.com；单并发最接近真实单线程速度，并发高会互相抢带宽、结果偏低。")
                .font(.caption).foregroundColor(Retro.dimText)
        }
    }

    private var footerCard: some View {
        RetroCard {
            Text("只连接 Cloudflare 官方网段，不请求第三方站点。每个 IP 先测端口 TCP 延迟，再做 TLS 握手测试（握手不通直接淘汰）。客户端里 SNI 和 Host 保持填域名，IP 只填服务器地址一栏，并保留一个域名直连节点兜底。")
                .font(.caption)
                .foregroundColor(Retro.dimText)
        }
    }

    // MARK: Helpers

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
