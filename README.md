# cf-opt-ip-ios

Cloudflare 优选 IP 的 iOS 原生版，和桌面版 [cf-opt-ip](https://github.com/sghdgbbxhshjhsd-pixel/cf-opt-ip) 同一套规则：

- **只测 Cloudflare 官方 IP 段**（`cloudflare.com/ips-v4`），不掺社区列表、不测第三方 IP。
- **快速模式（默认）**：每个官方网段随机取样 8 个 IP，共约 120 个，每次运行都不一样，几分钟出结果。
- **全样本模式**：全部官方网段每个 /24 随机取 1 个，共约 5956 个。
- **不按机房筛选**：延迟和速度都是从你当前网络实测的，排序本身已经包含了距离和路由的影响，再按机房过滤只会扔掉候选（快速模式取样少时尤其明显）。机房代码只在结果里显示供参考。
- **443 端口 + TLS 握手测试**：每个 IP 先测 443 的 TCP 连接延迟，再做一次 TLS 握手（SNI `speed.cloudflare.com`，同时取机房代码）。TLS 握手不通的 IP 直接淘汰——裸 TCP 能连但 TLS 不通的 IP，对 VLESS+WS+TLS 节点没用。结果里同时显示 TCP 延迟和 TLS 握手耗时。
- **验证域名**：对候选 IP 做 SNI 握手，只保留能通你域名的 IP（WS 节点对 `GET /` 回 400 算通，200/301/302 也算）。默认 `rncdn.10jqka.de5.net`，可改，留空不验证。
- **排序**：先按延迟筛，再对前 10 个测下载速度，最终按速度排序（速度相同看延迟）。手机版测速下载 10 MB（桌面版 20 MB），省流量。

## 安装（SideStore / AltStore 侧载）

IPA 未签名，需要侧载：

1. 到 [Releases](../../releases) 下载 `CFOptIP.ipa`（或从 Actions 构建产物里下载）。
2. 用 SideStore / AltStore 安装，装时会自动用你的 Apple ID 签名。
3. 免费 Apple ID 签名 7 天过期，SideStore 会自动续签（需保持 SideStore 的续签可用）。

## 构建

GitHub Actions 在 macOS 上云端打包（`.github/workflows/build-ipa.yml`）：XcodeGen 生成工程 → `xcodebuild` 无签名构建 → 打包未签名 IPA。推 `v*` 标签会自动发 Release。

本地构建需要 Mac + Xcode：

```bash
brew install xcodegen
xcodegen generate
open CFOptIP.xcodeproj
```

## 说明

- 工具测的是你当前网络到各 Cloudflare 边缘 IP 的表现，换网络（WiFi/流量）结果不同，优选 IP 也会随路由变化过期，变慢就重跑。
- 客户端里 SNI 和 Host 保持填域名，不要填 IP；IP 只填在服务器地址一栏。
- 保留一个域名直连的节点做兜底。
