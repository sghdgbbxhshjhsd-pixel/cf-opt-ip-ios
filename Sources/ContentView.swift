import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var optimizer = Optimizer()
    @State private var domain = "rncdn.10jqka.de5.net"
    @State private var mode: ScanMode = .quick
    @State private var region: RegionFilter = .all
    @State private var copied = false

    var body: some View {
        NavigationView {
            Form {
                Section("设置") {
                    HStack {
                        Text("验证域名")
                        TextField("留空不验证", text: $domain)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("模式", selection: $mode) {
                        ForEach(ScanMode.allCases, id: \.self) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    Picker("地区", selection: $region) {
                        ForEach(RegionFilter.allCases, id: \.self) { r in
                            Text(r.rawValue).tag(r)
                        }
                    }
                }

                Section {
                    if optimizer.isRunning {
                        Button("停止", role: .destructive) {
                            optimizer.stop()
                        }
                    } else {
                        Button("开始优选") {
                            copied = false
                            optimizer.start(mode: mode, domain: domain, region: region)
                        }
                    }
                    if !optimizer.statusText.isEmpty {
                        HStack(spacing: 8) {
                            if optimizer.isRunning {
                                ProgressView()
                            }
                            Text(optimizer.statusText)
                                .foregroundColor(.secondary)
                        }
                    }
                    if let error = optimizer.errorText {
                        Text(error).foregroundColor(.red)
                    }
                }

                if let best = optimizer.best {
                    Section("最佳 IP") {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(best.ip)
                                    .font(.title3.bold())
                                    .textSelection(.enabled)
                                Text(detailText(best))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button(copied ? "已复制" : "复制") {
                                UIPasteboard.general.string = best.ip
                                copied = true
                            }
                        }
                    }
                }

                if !optimizer.results.isEmpty {
                    Section("结果（按速度排序）") {
                        ForEach(optimizer.results) { r in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.ip)
                                    .font(.system(.body, design: .monospaced))
                                Text(detailText(r))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section {
                    Text("只测 Cloudflare 官方 IP 段。快速模式随机取样约 120 个 IP，每次不同；全样本测全部约 5956 个。验证域名只保留能通该域名的 IP（WS 节点回 400 算通）。结果按下载速度排序。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("CF优选")
            .onChange(of: mode) { newMode in
                region = newMode == .quick ? .all : .apac
            }
        }
    }

    private func detailText(_ r: IPResult) -> String {
        var parts: [String] = []
        if !r.colo.isEmpty { parts.append(r.colo) }
        parts.append(String(format: "延迟 %.0f ms", r.latencyMs))
        if let s = r.speedMBps {
            parts.append(String(format: "%.1f MB/s", s))
        }
        if let status = r.sniStatus {
            parts.append("SNI \(status)")
        }
        return parts.joined(separator: " · ")
    }
}
