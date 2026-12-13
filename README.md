# cf-opt-ip-ios

Cloudflare 优选 IP 的 iOS 原生版，和桌面版 [cf-opt-ip](https://github.com/sghdgbbxhshjhsd-pixel/cf-opt-ip) 同一套规则，界面做成可视化配置面板：

- **只测 Cloudflare 官方 IP 段**（`cloudflare.com/ips-v4`），不掺社区列表、不测第三方 IP。
- **取样模式**：快速扫描（每段随机抽样，数量可调，默认每段 20 个、约 300 候选，每次不同）/ 高覆盖（全部网段每个 /24 随机取 1 个，约 5956 个）/ 指定目标（自己填 IP 或域名测速，每行一个，域名先解析成 IP，指定目标全部测速、不按丢包/延迟上限淘汰）。
- **延迟测试可调**：探测端口（默认 443）、单次超时、每 IP 探测次数（算平均/最低延迟、抖动、丢包）、扫描并发、丢包上限、平均延迟上限（0 不限）。
- **443 + TLS 握手测试**：每个 IP 先测端口 TCP 延迟，再做 TLS 握手（SNI `speed.cloudflare.com`，同时取机房代码）。TLS 握手不通直接淘汰——裸 TCP 能连但 TLS 不通的 IP，对 VLESS+WS+TLS 节点没用。
- **域名验证可调**：开关、验证域名（默认 `rncdn.10jqka.de5.net`）、验证路径、验证候选数。只保留能通该域名的 IP（WS 节点回 400 算通，200/301/302 也算）。
- **下载测速可调**：测速候选数、数据量、时长上限、测速并发（单并发最接近真实单线程速度）。最终按速度排序。
- **不按机房筛选**：延迟和速度都是从你当前网络实测的，排序本身已包含距离和路由影响，再过滤只会扔掉候选。机房代码只在结果里显示。
- **概览与结果**：候选数、延迟合格数、最低延迟、最佳速度一目了然；结果按名次列出 IP、机房、延迟/抖动/丢包、TLS 耗时、速度条、域名验证状态；可复制最佳 IP、复制 CSV、复制 IP 列表。最近一次结果会保存，下次打开直接看。

## 安装（SideStore / 签名软件侧载）

IPA 带临时签名（ad-hoc），可导入签名软件或 SideStore 再签安装：

1. 到 [Releases](../../releases) 下载 `CFOptIP.ipa`。
2. 用 SideStore / AltStore / 签名软件导入安装。
3. 免费 Apple ID 签名 7 天过期，SideStore 会自动续签。

## 构建

GitHub Actions 在 macOS 上云端打包（`.github/workflows/build-ipa.yml`）：XcodeGen 生成工程 → `xcodebuild` 无签名构建 → ad-hoc 签名 → 打包 IPA。推 `v*` 标签自动发 Release。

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
- 高覆盖模式候选多，建议把每 IP 探测次数调低（如 2~3），否则耗时很长。
