# 澄镜 Verra v0.16.0（首个公开发行版）

无需购买服务器，也无需 99 美元苹果开发者账号。每位用户使用自己的免费 Cloudflare 账号建立专属连接通道，3 分钟即可在 iPad 上低延迟远程控制 Apple Silicon Mac。

---

## 快速开始（推荐）

在 Apple Silicon Mac（macOS 14+）打开「终端」，粘贴一行命令即可自动下载并弹出独立图形化窗口 **「澄镜安装助手」**：

```zsh
curl -fsSL https://raw.githubusercontent.com/WuTong260/verra/main/scripts/install.zsh | zsh
```

详细图文教程、工作原理与常见问题排查见：[README 项目主页](https://github.com/WuTong260/verra#readme) 与 [零基础用户安装指南](https://github.com/WuTong260/verra/blob/main/docs/%E7%94%A8%E6%88%B7%E5%AE%89%E8%A3%85%E6%8C%87%E5%8D%97.md)。

---

## 本次发布亮点

- **独立原生「澄镜安装助手」窗口**：支持原生标题栏拖动、右上角「保持置顶」对照操作与 Dock 一键唤回；5 步顺序解锁引导完成 Cloudflare 登录部署、Mac 端安装授权与 iPad 扫码配对，关闭窗口即自动退出不留后台进程。
- **Mac 端主机 (`Verra-0.16.0-arm64.dmg`)**：支持 HiDPI 虚拟屏自动适配 iPad 物理分辨率、低延迟硬件编码、剪贴板与音频同步。
- **iPad 端双路线自由选择**：
  - **路线 A（Safari 添加到主屏幕 PWA）**：扫码 30 秒搞定、永不过期。
  - **路线 B（原生 `VerraPad-0.16.0-unsigned.ipa`）**：100% 隐藏顶部状态栏的 2× Retina 真全屏、Apple Pencil Pro 240Hz 悬停 / 压感 / 倾角 / 旋转角与轻捏快捷栏、软键盘中文直通、Keychain 免扫码重连；支持 **Sideloadly**、**AltStore 官方源**，以及 **Xcode 一键导入签装 + 每 3.5 天纯 Wi-Fi 自动续期**（发行包已内置干净 `ios/` 工程源码与实时环境体检）。
- **AltStore 官方订阅源直链**：
  ```
  https://raw.githubusercontent.com/WuTong260/verra/main/docs/altstore-source.json
  ```

---

## 附件清单说明

| 文件名 | 用途 |
|---|---|
| `Verra-Release-Bundle-0.16.0-arm64.zip` | **完整离线发行包（推荐直接下载）**：内含「澄镜安装助手.app」、Mac 端 DMG、iPad 原生 IPA、Cloudflare 中继源码、干净 `ios/` 工程源码（供 Xcode 一键签装）与图文指南 |
| `Verra-0.16.0-arm64.dmg` | 单独的 Mac 端主程序安装包（Apple Silicon） |
| `VerraPad-0.16.0-unsigned.ipa` | 单独的 iPad 原生端未签名安装包（供 Sideloadly / AltStore 使用） |
| `altstore-source.json` | AltStore v2 应用源清单文件 |

> **国内网络提醒**：使用 Cloudflare 默认免费 `*.workers.dev` 通道时，Mac 与 iPad 需保持日常 VPN / 代理开启；若自行在 Cloudflare 绑定自有域名，可实现国内不开 VPN 直连。
