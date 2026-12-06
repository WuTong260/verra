# 澄镜 Verra v0.17.0 — Full Bilingual (EN / 中文) Release

**面向全平台用户与海外开发者的完整中英双语版本。**  
**Full English & Simplified Chinese localization across every Verra component — automatically following your macOS & iPadOS system language.**

### 一行命令直接体验 / One-Line Quick Start

```zsh
curl -fsSL https://raw.githubusercontent.com/WuTong260/verra/main/scripts/install.zsh | zsh
```

---

## 本版更新 / What's New in v0.17.0

- **全套中英双语自动适配 / Complete Bilingual Localization (EN & zh-CN)**：
  - **安装助手 (`Verra Setup Assistant.app` / 澄镜安装助手)**：原生窗口标题、菜单栏、5 步向导与全部弹窗自动随系统语言显示中文或英文，左下角新增 **`中文 | EN`** 即时切换按钮，后端日志与错误提示同步切换。
  - **Mac 主机端 (`Verra.app`)**：菜单栏状态项、下拉菜单、设置窗口及应用显示名自动随 macOS 系统语言在 `澄镜` 与 `Verra` 间切换。
  - **原生 iPad 端 (`VerraPad`)**：首页、扫码页、全屏悬浮栏、显示与 Apple Pencil Pro 设置页及连接状态提示全面中英双语化，自动跟随 iPadOS 语言。
  - **Safari Web / PWA 客户端 & 一行安装脚本**：自动识别浏览器 / 系统语言切换中英文，保留 `?lang=en` / `?lang=zh` 手动参数覆盖。
- **GitHub 门面双语升级 / Bilingual Storefront Assets**：
  - 新增全英文版 Social Preview 封面图（`docs/assets/social-preview-en.png`）与英文版安装助手截图，中文主页 `README.md` 与英文主页 `README.en.md` 各自配齐对应语言视觉素材。

---

## 发行包清单 / Release Assets

| 文件名 | 说明 / Description |
|---|---|
| `Verra-Release-Bundle-0.17.0-arm64.zip` | **完整离线发行包（推荐 / Recommended All-in-One Bundle）**：内含 `Verra Setup Assistant.app`（中文系统显示「澄镜安装助手」）、`Verra-0.17.0-arm64.dmg`、`VerraPad-0.17.0-unsigned.ipa`、Cloudflare Worker 源码、干净 `ios/` 工程源码与文档 |
| `Verra-0.17.0-arm64.dmg` | 单独的 Mac 端主程序安装包 / Standalone Apple Silicon Mac Host DMG |
| `VerraPad-0.17.0-unsigned.ipa` | 单独的 iPad 原生端未签名安装包 / Standalone Unsigned iPad IPA (for Sideloadly / AltStore) |
| `altstore-source.json` | AltStore 官方订阅源配置 / Official AltStore Source JSON |

---

## 升级说明 / Upgrade Notes

- **已部署好的老用户 / Existing Users**：无需重新部署 Cloudflare Worker，也无需重新配对 iPad。如需体验双语界面，可下载 `Verra-0.17.0-arm64.dmg` 覆盖安装，或在 AltStore 下拉刷新获取 `VerraPad 0.17.0` 更新。
- **全新安装 / Fresh Install**：直接运行上方一行命令，或在 [Releases](https://github.com/WuTong260/verra/releases/tag/v0.17.0) 下载 `Verra-Release-Bundle-0.17.0-arm64.zip` 解压后右键打开 `Verra Setup Assistant.app`。
