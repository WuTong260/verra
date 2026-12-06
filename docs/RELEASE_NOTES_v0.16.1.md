# 澄镜 Verra v0.16.1

> 修复 macOS 26/27 关闭设置窗口时偶发“澄镜意外退出”弹窗问题，并完善中英文文档与机型适配说明。

## 一键快速开始（macOS Apple Silicon）

在 Mac 上打开 **「终端」**，复制粘贴下面一行回车，将自动下载最新发行包并直接弹出图形化独立窗口 **「澄镜安装助手」**：

```zsh
curl -fsSL https://raw.githubusercontent.com/WuTong260/verra/main/scripts/install.zsh | zsh
```

## 本版更新（v0.16.1）

- **修复 macOS 26/27 关闭设置窗口崩溃弹窗**：修复打开菜单栏「澄镜设置」窗口并在关闭时，底层 GPUI 与 AppKit `NSDisplayCycleFlush` (`_NSTouchBarFinderObservation invalidate`) 产生 KVO 竞态导致弹出“‘澄镜’意外退出”的问题（`crates/verra-host/src/app/mod.rs`）。
- **完善中英双版文档与适配范围**：新增完整英文版 [README.en.md](https://github.com/WuTong260/verra/blob/main/README.en.md) 与语言切换，并补充 Mac（Apple Silicon / macOS 14+）、iPad（iPadOS 17+ / 浏览器 PWA 兜底）与 Apple Pencil 阶梯特性适配范围表。
- **同步版本构建**：`Verra-0.16.1-arm64.dmg`、`VerraPad-0.16.1-unsigned.ipa`、`澄镜安装助手.app` 与 `altstore-source.json` 均已同步升级至 `v0.16.1`。

## 附件清单

| 文件 | 说明 |
|---|---|
| `Verra-Release-Bundle-0.16.1-arm64.zip` | **完整离线发行包（推荐直接下载）**：内含「澄镜安装助手.app」、Mac 端 DMG、iPad 原生 IPA、Cloudflare 中继源码、干净 `ios/` 工程源码与图文指南 |
| `Verra-0.16.1-arm64.dmg` | 单独的 Mac 端主程序安装包（Apple Silicon） |
| `VerraPad-0.16.1-unsigned.ipa` | 单独的 iPad 原生端未签名安装包（供 Sideloadly / AltStore 使用） |
| `altstore-source.json` | AltStore / SideStore 官方订阅源清单（也可直接在仓库订阅 `https://raw.githubusercontent.com/WuTong260/verra/main/docs/altstore-source.json`） |

## 从 v0.16.0 升级

- **已部署好的老用户**：无需重新部署 Cloudflare Worker，也无需重新配对 iPad；直接下载 `Verra-0.16.1-arm64.dmg` 拖进「应用程序」覆盖原 `Verra.app` 后重新打开即可（如在系统设置中遇到权限提示，重新勾选一次录屏与辅助功能开关）。
- **AltStore 用户**：在 iPad 上打开 AltStore 下拉刷新源即可看到 `0.16.1` 更新。
