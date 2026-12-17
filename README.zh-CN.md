<div align="center">

<img src="docs/assets/social-preview.png" alt="澄镜 Verra — 免费、私密的 iPad 与 Apple Silicon Mac 远程桌面" width="100%" />

# 澄镜 (Verra)

[English](README.md) | **简体中文**

[![CI](https://github.com/WuTong260/verra/actions/workflows/ci.yml/badge.svg)](https://github.com/WuTong260/verra/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/WuTong260/verra?color=0ea5e9&label=Release)](https://github.com/WuTong260/verra/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-22c55e.svg)](LICENSE)
[![macOS](https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-111827?logo=apple&logoColor=white)](#适配机型与安装前准备)
[![iPadOS](https://img.shields.io/badge/iPadOS-17%2B%20%2F%20PWA-0284c7?logo=apple&logoColor=white)](#适配机型与安装前准备)
[![Cloudflare Workers](https://img.shields.io/badge/Signaling-Cloudflare%20Free%20Tier-f97316?logo=cloudflare&logoColor=white)](#工作原理与隐私安全)

**免费、私密、为 iPad 与 Apple Silicon Mac 打造的开源低延迟远程桌面。**  
用自己的免费 Cloudflare 账号建信令通道，画面点对点直传——无 VPS 月租、免 Tailscale、免 99 美元苹果开发者账号，与日常 VPN 和谐共存。

</div>

## 3 分钟快速开始

在 Apple Silicon Mac（`macOS 14+`）打开 **「终端」**，一行命令启动图形化安装助手：

```zsh
curl -fsSL https://raw.githubusercontent.com/WuTong260/verra/main/scripts/install.zsh | zsh
```

**1.** 一键登录免费 Cloudflare 建专属通道 → **2.** 授权 Mac 录屏与辅助功能 → **3.** iPad 扫码直连（30 秒 Safari 桌面版，或原生无状态栏真全屏 `VerraPad`）。

也可直接前往 [GitHub Releases](https://github.com/WuTong260/verra/releases/latest) 手动下载离线包，或查看下方 [详细安装与 5 步向导预览](#详细安装与-5-步向导预览)、[iPad 端两种路线详解](#ipad-端两种路线详解) 与 [零基础用户安装指南](docs/用户安装指南.md)。

> **国内网络提示**：使用默认免费 `*.workers.dev` 网址时，Mac 与 iPad 保持日常 VPN / 代理开启即可（兼容 Clash / Surge / Shadowrocket）；也可在助手第 2 步绑定托管在 Cloudflare 的自有域名实现免 VPN 直连。

---

## 目录

- [3 分钟快速开始](#3-分钟快速开始)
- [为什么选择澄镜](#为什么选择澄镜)
- [工作原理与隐私安全](#工作原理与隐私安全)
- [适配机型与安装前准备](#适配机型与安装前准备)
- [详细安装与 5 步向导预览](#详细安装与-5-步向导预览)
- [iPad 端两种路线详解](#ipad-端两种路线详解)
- [常见问题（FAQ）](#常见问题faq)
- [仓库结构与开发者构建](#仓库结构与开发者构建)
- [开源许可与致谢](#开源许可与致谢)

---

## 为什么选择澄镜

- **全程零成本自托管**：借用全球知名平台 Cloudflare 的免费额度（每天 10 万次请求，个人使用根本用不完、无需绑定银行卡），没有云服务器月租。
- **画面私密点对点直传**：Cloudflare 仅帮你的 Mac 和 iPad 互相找到对方，**绝不经过、也不保存你的电脑屏幕画面**；所有配对通行证只存在你自己的两台设备里。
- **专为无外接键盘 iPad 与 Apple Pencil Pro 打磨**：
  - 自动创建匹配 iPad 物理分辨率的 **2× Retina HiDPI 虚拟屏**（无屏 Mac mini 也能直接点亮高清画面）；
  - 原生版支持 **100% 隐藏顶部状态栏真全屏**、Apple Pencil Pro **240Hz 悬停预览 / 压感 / 倾角 / 笔身旋转角 / 轻捏呼出快捷栏**；
  - 支持「直点 / 触控板」双触控模式、iPadOS 软键盘中文拼音 / 听写直通，以及内置常用 macOS 组合键胶囊（`Esc`、`⌘C`、`⌘V`、`⌘Z`、`⌘Tab`、`⌘Space` 等）。
- **傻瓜式独立安装助手**：不是命令行折腾工具，而是原生 macOS 图形化向导窗口（支持拖动、置顶对照浏览器操作，每一步按顺序完成后自动解锁下一步，关闭窗口即自动退出不留后台进程）。

---

## 工作原理与隐私安全

```mermaid
flowchart LR
  iPad["你的 iPad (Safari PWA 或 原生 VerraPad)"]
  CF["你自己的免费 Cloudflare Worker (仅做握手找人，不经画面)"]
  Mac["你的 Mac (Verra.app 硬件编码与虚拟屏)"]

  iPad <-->|"1. 加密握手交换地址"| CF
  Mac <-->|"1. 加密握手交换地址"| CF
  iPad <==>|"2. WebRTC 端到端加密直传高清画面/音频/触控"| Mac
```

- **完全隔离**：每个人的信令通道都部署在**他自己的 Cloudflare 账号**下，不经过任何作者或第三方公共服务器。
- **授权透明**：安装助手通过 Cloudflare 官方 OAuth 网页授权部署，**看不到、也不保存你的 Cloudflare 账号密码**。
- **开源可查**：一键引导脚本 [scripts/install.zsh](scripts/install.zsh)、安装助手源码 [assistant/](assistant/) 与极简中继源码 [relay/](relay/) 全部公开透明，可先审阅再运行。

---

## 适配机型与安装前准备

| 端侧 | 适配范围 | 说明 |
|---|---|---|
| **被控 Mac** | **Apple Silicon（M1 / M2 / M3 / M4 全系）**<br>最低声明 `macOS 13.0`，推荐 **`macOS 14` 及以上** | 覆盖 Mac mini / MacBook Air / MacBook Pro / iMac / Mac Studio / Mac Pro（无屏 Mac mini 自动创建 2× Retina HiDPI 虚拟屏）。**暂不支持 Intel Mac（x86_64）、Windows 或 Linux 主机**。 |
| **原生 iPad App<br>（路线 B：`VerraPad`）** | **仅限 iPad，`iPadOS 17.0` 及以上**（无需外接键盘） | 覆盖所有可升级 iPadOS 17+ 的机型：iPad Pro 12.9"（第 2 代及更新）/ 10.5" / 11" 全系、iPad Air（第 3 代及更新）、iPad（第 6 代及更新）、iPad mini（第 5 代及更新）。暂不支持安装到 iPhone。 |
| **浏览器 PWA<br>（路线 A：兜底与跨端）** | 支持 WebRTC 的现代浏览器 | 停留在 **iPadOS 15 / 16** 的老款 iPad 仍可用路线 A 正常连入；**iPhone、另一台 Mac、Windows / Android 浏览器**也可直接打开配对链接应急使用（手势与布局优先针对 iPad 横屏优化）。 |
| **Apple Pencil 阶梯支持** | 无笔 / 普通 Pencil / Apple Pencil Pro | 无笔纯触控完全可用；普通 Pencil（1代 / 2代 / USB-C）支持压感与倾角（支持悬停的机型可用 240Hz 悬停预览）；**Apple Pencil Pro**（需 iPadOS 17.5+）额外支持笔身旋转角与轻捏呼出快捷栏。 |
| **免费邮箱** | 任意常用邮箱 | 用于注册免费 Cloudflare 账号（**不需要信用卡或银行卡**）。 |

---

## 详细安装与 5 步向导预览

### 一行命令说明与手动离线安装

- **在线一行命令**：上方 [3 分钟快速开始](#3-分钟快速开始) 中的脚本会自动完成下载最新发行包 → 解压 → 解除 macOS 隔离属性（避免未公证弹窗）→ **直接弹出独立图形化窗口「澄镜安装助手」**。如果本机没有装过 Node.js，安装助手会在窗口内静默准备好便携版运行环境，不会触发 2 GB 的 Xcode 命令行工具安装弹窗。
- **手动下载离线发行包**（适合发给朋友或离线保存）：
  1. 前往 [GitHub Releases](https://github.com/WuTong260/verra/releases/latest) 下载最新版的 `Verra-Release-Bundle-0.18.0-arm64.zip` 并双击解压。
  2. 在解压后的文件夹里，对 **`澄镜安装助手`**（英文系统显示 `Verra Setup Assistant.app`）**右键 → 打开**（首次打开未公证软件需右键确认一次）。

> 需要更细致的图文步骤说明，可直接阅读：[零基础用户安装指南](docs/用户安装指南.md)。

### 「澄镜安装助手」5 步流程预览

<table>
  <tr>
    <td width="50%"><img src="docs/assets/setup-assistant-welcome.png" alt="澄镜安装助手欢迎页" /></td>
    <td width="50%"><img src="docs/assets/setup-assistant-ipad.png" alt="澄镜安装助手 iPad 双路线选择" /></td>
  </tr>
  <tr>
    <td align="center"><sub>独立原生窗口：零命令行门槛，支持中/英即时切换</sub></td>
    <td align="center"><sub>iPad 端自由二选一：30 秒 Safari 桌面版 / 原生真全屏版</sub></td>
  </tr>
</table>

打开独立窗口后，只需按左侧 5 步依次点选（当前步骤完成后，右下角「下一步」按钮会自动亮起）：

1. **开始**：快速了解免费额度、画面直传隐私保护与国内网络提示。
2. **建专属通道**：
   - 还没有 Cloudflare 账号？点击 **「没账号？1 分钟免费注册教程」** 按 3 步免费注册并认领 `*.workers.dev` 免费网址（免绑卡）。
   - 点击 **「去 Cloudflare 登录并建好」**，在弹出的官方页面点一次蓝色 `Allow`，约 20–30 秒自动部署并校验通道就绪。
   - 若有自有域名，可点 **「绑定自有域名」** 切换为国内免 VPN 直连地址。
3. **准备电脑**：
   - 一键将 `Verra.app` 安装到 `/Applications` 并自动写入你的专属通道地址。
   - 按按钮跳转系统设置，打开 **「录屏与系统录音」** 与 **「辅助功能」** 两个开关，勾选「开机自动启动」并点击 **「启动澄镜并上线」**。
4. **连上 iPad**：
   - 助手现场在本地生成一次性配对二维码（绝不上传任何云端），自由选择下方 **路线 A（Safari 添加到主屏幕）** 或 **路线 B（原生 iPad App）** 扫码连入。
5. **完成**：
   - 汇总全部配置状态，可随时在此查看或一键移除已配对的旧 iPad，点关闭窗口即可结束安装助手。

---

## iPad 端两种路线详解

两条路线可**同时保留、互为备份**（比如平时用路线 B 享受极致全屏，出门超 7 天没续签时直接点路线 A 应急）：

| 对比维度 | 路线 A：浏览器添加到主屏幕（PWA） | 路线 B：原生 iPad App（`VerraPad.ipa`） |
|---|---|---|
| 上手时间 | **约 30 秒（推荐大多数用户）** | 约 3 分钟 |
| 证书续期 | **永不过期，零维护** | 免费 Apple ID 每 7 天续期（支持 Wi-Fi 自动续期） |
| 顶部状态栏 | 保留一条极细系统状态栏 | **100% 隐藏状态栏，Mac 菜单栏贴顶真全屏** |
| Apple Pencil Pro | 压感 / 倾角 / 绘画可用 | 额外支持 **240Hz 悬停预览 + 轻捏呼出快捷栏** |
| 配对体验 | 扫码后保存通行证，点桌面图标秒连 | 原生相机扫码，通行证加密存入 iOS 钥匙串 |

### 路线 A：Safari 添加到主屏幕（30 秒搞定、永不过期）
1. 用 iPad 相机扫安装助手第 4 步的二维码，在 **Safari** 中打开。
2. 点击 Safari 右上角 **分享图标 → 添加到主屏幕**。
3. 回到 iPad 桌面点开「澄镜」图标，按提示确认一次配对即可，以后每次点开直接秒连。

### 路线 B：免费安装原生 iPad App（无需 99 美元开发者账号）
安装助手第 4 步内置了 **3 种免费安装方式** 任选其一：

1. **方式 1：普通安装（推荐，免装 Xcode，使用免费 [Sideloadly](https://sideloadly.io)）**
   - 在助手里一键导出 `VerraPad-0.18.0-unsigned.ipa` 到「下载」文件夹；
   - 数据线连上 iPad，把 `.ipa` 拖进 Sideloadly，填自己的免费 Apple ID，勾上 **Wi-Fi Refresh** 点 Start；
   - 在 iPad 开启「开发者模式」并信任证书后，打开「澄镜」扫码即可。
2. **方式 2：AltStore（像应用商店一样一键安装与同 Wi-Fi 自动续期）**
   - 在助手里点击 **「复制订阅源链接」**，打开 iPad 上的 **AltStore → Sources → `+`** 粘贴下方官方源地址即可直接安装和接收更新：
     ```
     https://raw.githubusercontent.com/WuTong260/verra/main/docs/altstore-source.json
     ```
3. **方式 3：Xcode 一键导入签装 + 每 3.5 天纯 Wi-Fi 自动续期（本机有 Xcode 时最稳、零第三方工具）**
   - 发行包已自带干净的 `ios/` 工程源码；
   - 装好免费 Xcode 并登录你的免费 Apple ID，数据线连上 iPad 点信任并开启开发者模式；
   - 在助手方式 3 中确认 **Xcode / Apple ID / iPad** 三个体检灯变绿后，点 **「一键导入、签装并开启自动续期」**，助手会自动导入工程、生成不冲突的专属签名包名、编译推送装进 iPad，并配好后台每 3.5 天纯 Wi-Fi 自动续期（内附手把手详细图文教程弹窗）。

---

## 常见问题（FAQ）

**1. Cloudflare 免费版真的不会扣费吗？**
不会。注册时选 Free（0 元/月）并跳过绑卡即可。免费版每天提供 10 万次 Workers 请求，而澄镜只在每次建立连接时握手几次，个人使用几乎不可能用完。

**2. 打开「澄镜安装助手」或 `Verra.app` 时，macOS 提示“无法验证开发者 / 来自身份不明开发者”怎么办？**
因为本开源项目零成本免费分发，未向苹果购买付费公证账号。使用上方 [3 分钟快速开始](#3-分钟快速开始) 的一行命令安装时脚本会自动解除隔离不会弹窗；若是手动下载压缩包解压，首次打开时**右键图标 → 选择「打开」**确认一次即可。

**3. 会和我平时用的 Clash / Surge / Shadowrocket 等 VPN 冲突吗？**
完全不冲突。澄镜不需要安装 Tailscale 或接管虚拟网卡，可以与你日常的代理软件和平共存。

**4. iPad 扫码后一直卡在「正在连接」、超时，或在手机 5G 热点 / 公司校园网连不上怎么办？**
- **信令阶段连不上**：如果用的是默认免费 `*.workers.dev`，请确认 **Mac 和 iPad 两边都开启了代理/VPN**（特别注意：iPad 开启开发者模式重启后 VPN 会自动断开，记得重新打开），并确认 Mac 顶部菜单栏能看到「澄镜」图标且显示在线。
- **在 5G 热点 / 酒店 Wi-Fi / 公司校园网下直连超时**：这类网络往往会限制 WebRTC 点对点直连（对称 NAT 或防火墙限制）。打开 Mac 安装助手 **第 2 步「建专属通道」**，展开底部的 **「外网增强：配置免费 TURN」**，按 3 步指引在 Cloudflare 控制台（Realtime / Calls → TURN）创建免费 Key（每月自带 **1 TB 免费流量**，个人使用零费用）填入验证即可自动启用外网兜底。

**5. 重装或覆盖 `Verra.app` 后，提示没有录屏或辅助功能权限怎么办？**
打开 macOS **系统设置 → 隐私与安全性**，分别进入「录屏与系统录音」和「辅助功能」，选中列表里旧的「澄镜 / Verra」点左下角 **`-`** 删除，再点 **`+`** 重新选择 `/Applications/Verra.app` 即可。

**6. 如何取消某台旧 iPad 的权限，或者彻底卸载？**
- **取消单台 iPad 权限**：在安装助手第 5 步或 Mac 菜单栏「澄镜 → 已配对设备」里点击移除，毫秒级立即失效。
- **彻底卸载**：退出并删除 `/Applications/Verra.app`，清理 `~/Library/Application Support/Verra`、`~/Library/Caches/VerraSetup` 与 `~/Library/Caches/VerraPadRenew`；如开启过 Xcode 自动续签，运行 `ios/scripts/verra-ipad-renew.zsh uninstall` 即可。

---

## 仓库结构与开发者构建

```text
verra/
├── crates/verra-host/   # macOS Rust 主机端（ScreenCaptureKit、HiDPI 虚拟屏、硬件编码、输入注入）
├── web/                 # 中英双语 Web / PWA 客户端（自动随浏览器语言切换）
├── relay/               # 极简 Cloudflare Worker + Durable Object 信令中继（约 285 行）
├── ios/                 # 原生 iPadOS 客户端 VerraPad（SwiftUI + WebRTC）与自动续签脚本
├── assistant/           # 独立原生 macOS 图形化安装助手（Swift WKWebView + 零依赖 Node 后端）
├── scripts/             # Mac 端打包、Relay 部署、离线发行包构建与在线一行引导脚本
└── docs/                # 零基础用户安装指南、开发者构建文档与 AltStore 官方订阅源
```

开发者从源码编译、打包与手动部署请参考：
- [开发者快速开始与构建说明](docs/快速开始.md)
- [iPad 原生版构建与无线自动续签说明](ios/README.md)

---

## 开源许可与致谢

本项目采用 [MIT 协议](LICENSE) 开源。仓库内的 macOS Rust 主机核心与 Web 基础架构基于 MIT 协议的开源项目 **Glass v0.16.0**（Nathan Tarasiuk）演进并深度定制，完整第三方开源组件与版权声明请参阅 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
