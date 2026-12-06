# 澄镜 Verra v0.18.0 — Free TURN Boost, Multi-Display Switching & Automated CI

**外网穿透兜底、原生 iPad 多屏快切与自动化 CI 质量守门全面就绪。**  
**Free Cloudflare Realtime TURN fallback, native iPad multi-display quick switching, staged connection diagnostics, and automated GitHub Actions CI.**

### 一行命令直接体验 / One-Line Quick Start

```zsh
curl -fsSL https://raw.githubusercontent.com/WuTong260/verra/main/scripts/install.zsh | zsh
```

---

## 本版更新 / What's New in v0.18.0

1. **免费 TURN 外网增强与分阶段超时诊断 / Free Cloudflare Realtime TURN Boost & Staged Diagnostics**
   - **安装助手第 2 步可选增强面板**：在「建专属通道」下方新增默认折叠的「外网增强：配置免费 TURN」卡片（Cloudflare Realtime / Calls 每月含 1 TB 免费流量，个人使用零费用），支持先实时验活凭证，再通过 `stdin` 安全写入 Worker Secrets，本地绝不落盘明文 API Token，且不阻塞原有 5 步安装流程。
   - **iPad 原生端与 Web 端分阶段精准诊断**：连接超时或中断时，精准区分「信令不可达（常见于代理或 VPN 断开）」「Mac 主机离线」「主机未响应」与「对称 NAT / 防火墙阻断（未开启 TURN）」，直接给出可操作修复提示，彻底告别模糊超时报错。

2. **原生 `VerraPad` 多显示器快速切换 / Native `VerraPad` Multi-Display Quick Switching**
   - **双入口无缝切屏**：检测到 Mac 接入多块显示器时，自动在全屏底部展开快捷栏显示紧凑切屏按钮（双屏轻点即轮切、长按展开菜单；三屏及以上展开完整列表），同时在设置页「显示模式」下方提供含分辨率与 HiDPI 逻辑尺寸的完整显示器选择器；单屏或无屏 Mac mini 下自动隐藏，界面保持零干扰。
   - **跨屏零坐标偏移**：切换不同比例显示器或从适配模式切回时，自动平滑退出虚拟适配屏并同步刷新视频视口基准与硬件光标投影，确保触控、Apple Pencil Pro 与鼠标坐标零偏移。

3. **GitHub Actions 自动化 CI 与隐私守门 / GitHub Actions CI & Privacy Guard**
   - 新增跨平台零依赖守门脚本 `scripts/check-privacy.mjs`，自动拦截非空 Apple Team ID、本机绝对路径、私有域名残留、高危密钥特征以及安装助手中英双语键缺失。
   - 新增 3 路并行 GitHub Actions CI 工作流（Node 单元与隐私检查、`VerraCore` Swift 协议核测试、`verra-proto` Rust 跨端协议测试），持续守护每次提交与 PR 质量。

---

## 发行包清单 / Release Assets

| 文件名 | 说明 / Description |
|---|---|
| `Verra-Release-Bundle-0.18.0-arm64.zip` | **完整离线发行包（推荐 / Recommended All-in-One Bundle）**：内含 `Verra Setup Assistant.app`（中文系统显示「澄镜安装助手」）、`Verra-0.18.0-arm64.dmg`、`VerraPad-0.18.0-unsigned.ipa`、Cloudflare Worker 源码、干净无个人签名的 `ios/` 工程源码与文档 |
| `Verra-0.18.0-arm64.dmg` | 单独的 Mac 端主程序安装包 / Standalone Apple Silicon Mac Host DMG |
| `VerraPad-0.18.0-unsigned.ipa` | 单独的 iPad 原生端未签名安装包 / Standalone Unsigned iPad IPA (for Sideloadly / AltStore) |
| `altstore-source.json` | AltStore 官方订阅源配置 / Official AltStore Source JSON |

---

## 升级说明 / Upgrade Notes

- **已部署好的老用户 / Existing Users**：无需重新部署 Cloudflare Worker，也无需重新配对 iPad。
  - 按需下载 `Verra-0.18.0-arm64.dmg` 覆盖安装 Mac 端，或在 AltStore 下拉刷新获取 `VerraPad 0.18.0` 体验多屏切换与精准诊断。
  - 若常在 4G/5G 手机热点或公司/酒店网络下连不上，可随时打开安装助手，在第 2 步展开「外网增强（免费 TURN）」填入免费的 Cloudflare Realtime TURN Key 一键开启即可。
- **全新安装 / Fresh Install**：直接运行上方一行命令，或在 [Releases](https://github.com/WuTong260/verra/releases/tag/v0.18.0) 下载 `Verra-Release-Bundle-0.18.0-arm64.zip` 解压后右键打开 `Verra Setup Assistant.app`。
