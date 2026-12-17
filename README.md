<div align="center">

<img src="docs/assets/social-preview-en.png" alt="Verra — Free, Private Remote Desktop for iPad & Apple Silicon Mac" width="100%" />

# Verra (澄镜)

**English** | [简体中文](README.zh-CN.md)

[![CI](https://github.com/WuTong260/verra/actions/workflows/ci.yml/badge.svg)](https://github.com/WuTong260/verra/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/WuTong260/verra?color=0ea5e9&label=Release)](https://github.com/WuTong260/verra/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-22c55e.svg)](LICENSE)
[![macOS](https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-111827?logo=apple&logoColor=white)](#supported-devices--prerequisites)
[![iPadOS](https://img.shields.io/badge/iPadOS-17%2B%20%2F%20PWA-0284c7?logo=apple&logoColor=white)](#supported-devices--prerequisites)
[![Cloudflare Workers](https://img.shields.io/badge/Signaling-Cloudflare%20Free%20Tier-f97316?logo=cloudflare&logoColor=white)](#architecture--privacy)

**A free, private, open-source low-latency remote desktop built for iPad and Apple Silicon Macs.**  
Deploy your own free Cloudflare signaling channel while video, audio, and input stream peer-to-peer — **no VPS, no Tailscale, no $99 Apple Developer account**, and full VPN coexistence.

</div>

## Quick Start

Launch the native macOS **Setup Assistant** on your Apple Silicon Mac (`macOS 14+`) in one command (~3 minutes total):

```zsh
curl -fsSL https://raw.githubusercontent.com/WuTong260/verra/main/scripts/install.zsh | zsh
```

**1.** Sign in to your free Cloudflare account (1-click OAuth) → **2.** Grant macOS Screen Recording & Accessibility → **3.** Scan the local QR code on iPad (30s Safari PWA or native full-screen `VerraPad`).

Prefer an offline download? Grab the latest bundle from [GitHub Releases](https://github.com/WuTong260/verra/releases/latest), or see [Installation Details & 5-Step Walkthrough](#installation-details--5-step-walkthrough) and [Two iPad Client Routes](#two-ipad-client-routes) below.

---

## Table of Contents

- [Quick Start](#quick-start)
- [Why Verra](#why-verra)
- [Architecture & Privacy](#architecture--privacy)
- [Supported Devices & Prerequisites](#supported-devices--prerequisites)
- [Installation Details & 5-Step Walkthrough](#installation-details--5-step-walkthrough)
- [Two iPad Client Routes](#two-ipad-client-routes)
- [FAQ](#faq)
- [Repository Structure & Building from Source](#repository-structure--building-from-source)
- [License & Acknowledgements](#license--acknowledgements)

---

## Why Verra

- **Zero-Cost Self-Hosting**: Runs on Cloudflare Workers Free Tier (100,000 requests/day, no credit card required) with no monthly server rental.
- **Private Peer-to-Peer Streaming**: Cloudflare only helps your Mac and iPad discover each other; **your screen never passes through or gets stored on Cloudflare or any third-party server**. Pairing passes live exclusively on your own two devices.
- **Tailored for Keyboard-Less iPads & Apple Pencil Pro**:
  - Automatically creates a **2× Retina HiDPI virtual display** matching your iPad's exact physical resolution (works great on headless Mac minis);
  - Native iPad client delivers **100% true fullscreen with no status bar**, plus **240Hz Apple Pencil Pro hover, pressure, tilt, barrel roll, and squeeze quick-bar**;
  - Includes Direct Touch & Trackpad modes, native iPadOS soft-keyboard IME pass-through, and a floating macOS shortcut capsule (`Esc`, `⌘C`, `⌘V`, `⌘Z`, `⌘Tab`, `⌘Space`, etc.).
- **Standalone Native macOS Setup Assistant**: A clean native window (movable, resizable, optional Always-on-Top toggle, Dock reopen support) with sequential step gating. Closing the window cleanly stops its local helper process with zero background leftovers.
- **Full Bilingual UI (English & Simplified Chinese)**: The Setup Assistant, macOS host menu bar & settings, native `VerraPad`, Safari PWA, and one-line installer automatically match your system language, with an instant `中文 / EN` toggle built into the Setup Assistant.

---

## Architecture & Privacy

```mermaid
flowchart LR
  iPad["Your iPad (Safari PWA or Native VerraPad)"]
  CF["Your Own Free Cloudflare Worker (Signaling handshake only, no video)"]
  Mac["Your Mac (Verra.app hardware encoding & HiDPI virtual display)"]

  iPad <-->|"1. Signed WebRTC signaling handshake"| CF
  Mac <-->|"1. Signed WebRTC signaling handshake"| CF
  iPad <==>|"2. End-to-end encrypted P2P video, audio & input"| Mac
```

- **Per-User Isolation**: Every user deploys to their own free Cloudflare account — nothing is shared with the author or any public relay.
- **Zero Password Handling**: Cloudflare deployment uses official browser OAuth (`wrangler`); the Setup Assistant never sees or stores your Cloudflare password.
- **Fully Auditable**: The one-liner bootstrapper ([scripts/install.zsh](scripts/install.zsh)), Setup Assistant ([assistant/](assistant/)), and ~285-line Worker ([relay/](relay/)) are 100% open source.

---

## Supported Devices & Prerequisites

| Component | Compatibility | Notes |
|---|---|---|
| **Host Mac** | **Apple Silicon (M1 / M2 / M3 / M4)**<br>Minimum `macOS 13.0`, **`macOS 14`+ recommended** | Works on Mac mini, MacBook Air/Pro, iMac, Mac Studio, and Mac Pro (headless Mac minis automatically get a 2× Retina HiDPI virtual display). **Intel Macs (x86_64), Windows, and Linux hosts are not supported** in current prebuilt binaries. |
| **Native iPad App<br>(Route B: `VerraPad`)** | **iPad only, `iPadOS 17.0` or newer** (no external keyboard needed) | Supports every iPad capable of iPadOS 17+: iPad Pro 12.9" (2nd gen+), 10.5" & all 11" models, iPad Air (3rd gen+), iPad (6th gen+), and iPad mini (5th gen+). Not installable on iPhone. |
| **Browser PWA<br>(Route A: Fallback)** | Modern browsers with WebRTC | Older iPads on **iPadOS 15 / 16** can still connect via Route A. **iPhone, another Mac, Windows, and Android browsers** can also open the pairing link in a pinch (UI and touch gestures are tailored for landscape iPad use). |
| **Apple Pencil Tiers** | Touch-only / Standard Pencil / Apple Pencil Pro | Works fully with finger touch alone; Apple Pencil (1st / 2nd gen / USB-C) supports pressure & tilt (240Hz hover on hover-capable iPads); **Apple Pencil Pro** (iPadOS 17.5+) adds barrel roll and squeeze quick-bar. |
| **Email Address** | Any email address | For a free Cloudflare account (**no credit card required**). |

---

## Installation Details & 5-Step Walkthrough

### How the One-Liner Works & Manual Offline Install

- **One-line installer**: The command in [Quick Start](#quick-start) downloads the latest release bundle, unzips it, clears macOS quarantine flags (`xattr -cr` to avoid Gatekeeper warnings), and launches the standalone **Verra Setup Assistant** window automatically. If Node.js is not installed on your Mac, the assistant silently downloads a portable arm64 Node runtime into its cache without triggering the 2 GB Xcode Command Line Tools prompt.
- **Manual offline bundle**:
  1. Download `Verra-Release-Bundle-0.18.0-arm64.zip` from [GitHub Releases](https://github.com/WuTong260/verra/releases/latest) and unzip it.
  2. **Right-click → Open** on `Verra Setup Assistant.app` (required once on first launch for ad-hoc signed open-source apps).

<details>
<summary><strong>Network Note for Mainland China (中国大陆网络说明)</strong></summary>

When using Cloudflare's default free `*.workers.dev` subdomain in Mainland China, keep your regular VPN / proxy enabled on both your Mac and iPad (fully compatible with Clash, Surge, Shadowrocket, etc.). If you own a domain managed on Cloudflare, you can bind a custom domain directly inside Step 2 of the Setup Assistant for direct access without a VPN.

</details>

### 5-Step Setup Assistant Walkthrough

<table>
  <tr>
    <td width="50%"><img src="docs/assets/setup-assistant-welcome-en.png" alt="Verra Setup Assistant Welcome" /></td>
    <td width="50%"><img src="docs/assets/setup-assistant-ipad-en.png" alt="Verra Setup Assistant iPad Route Picker" /></td>
  </tr>
  <tr>
    <td align="center"><sub>Standalone native macOS wizard (~3 minutes, live EN / 中文 switch)</sub></td>
    <td align="center"><sub>Pick 30-second Safari PWA or native true-fullscreen VerraPad</sub></td>
  </tr>
</table>

Follow the 5 sequential steps in the left sidebar (the Next button automatically activates once the current step is complete):

1. **Welcome**: Quick overview of Cloudflare's free tier, P2P privacy, and VPN compatibility.
2. **Create Your Private Channel**:
   - New to Cloudflare? Open the built-in 1-minute signup guide, register with email (Free tier, skip credit card), and claim your free `*.workers.dev` subdomain under **Workers & Pages**.
   - Click the deploy button, approve once in Cloudflare's official OAuth browser page (`Allow`), and wait ~20–30 seconds for automatic deployment and health check.
   - Optionally bind your own Cloudflare-managed custom domain for VPN-free direct access.
3. **Prepare Your Mac**:
   - One-click install `Verra.app` into `/Applications` with your relay URL pre-configured.
   - Jump straight to macOS System Settings to enable **Screen & System Audio Recording** and **Accessibility**, enable Launch at Login, and bring your Mac online.
4. **Connect Your iPad**:
   - Generates a one-time pairing QR code locally (never sent to any cloud). Pick **Route A (Safari Add to Home Screen)** or **Route B (Native iPad App)** below and scan to pair.
5. **Done**:
   - View live status, revoke any old paired iPad instantly, and close the window when finished.

---

## Two iPad Client Routes

You can keep **both routes installed at the same time** (use Route B daily for borderless fullscreen, and keep Route A as a never-expiring backup when traveling):

| Comparison | Route A: Safari Home Screen (PWA) | Route B: Native iPad App (`VerraPad.ipa`) |
|---|---|---|
| Setup Time | **~30 seconds (Best for most users)** | ~3 minutes |
| 7-Day Signing Expiry | **Never expires, zero maintenance** | Free Apple ID renews every 7 days (Wi-Fi auto-refresh supported) |
| Top Status Bar | Keeps thin iPadOS status bar | **100% hidden status bar, edge-to-edge 2× Retina fullscreen** |
| Apple Pencil Pro | Pressure & tilt supported | Adds **240Hz hover preview + squeeze shortcut bar** |
| Reconnection | Saved pass in Home Screen app | Native camera QR + encrypted iOS Keychain pass |

### Route A: Safari Add to Home Screen (30 Seconds, Never Expires)
1. Scan the QR code in Step 4 with your iPad Camera and open it in **Safari**.
2. Tap Safari's **Share button → Add to Home Screen**.
3. Open the new **Verra** icon on your Home Screen and confirm pairing once. Future launches connect directly.

### Route B: Free Native iPad App (No $99 Apple Developer Account Needed)
Step 4 of the Setup Assistant provides **3 free installation methods**:

1. **Method 1: Sideloadly (Recommended, No Xcode Needed)**
   - Click export in the assistant to save `VerraPad-0.18.0-unsigned.ipa` to your Downloads folder.
   - Connect your iPad via USB, drag the `.ipa` into free [Sideloadly](https://sideloadly.io), sign in with your own free Apple ID, check **Wi-Fi Refresh**, and click **Start**.
   - On your iPad, enable **Developer Mode** (*Settings → Privacy & Security → Developer Mode*) and trust your certificate (*Settings → General → VPN & Device Management*), then open Verra and scan the QR code.
2. **Method 2: AltStore (App-Store Style Install & Wi-Fi Refresh)**
   - Click **Copy Source URL** in the assistant, open **AltStore → Sources → `+`** on your iPad, and add the official source URL:
     ```
     https://raw.githubusercontent.com/WuTong260/verra/main/docs/altstore-source.json
     ```
3. **Method 3: One-Click Xcode Sign & Install + 3.5-Day Silent Wi-Fi Auto-Renew (Zero Third-Party Tools)**
   - The release bundle includes the clean `ios/` Xcode project source tree.
   - Install free **Xcode** from the Mac App Store, sign in with your free Apple ID (*Xcode → Settings → Accounts → `+`*), connect your iPad via USB, tap **Trust**, and enable **Developer Mode**.
   - In Method 3, verify the 3 live readiness badges (**Xcode**, **Apple ID**, **iPad**) turn green and click **One-Click Import, Sign, Install & Enable Auto-Renew**. The assistant automatically imports the project, assigns a collision-free bundle ID, signs and installs `VerraPad` onto your iPad, and installs a macOS `LaunchAgent` that silently renews over home Wi-Fi every 3.5 days.

---

## FAQ

**1. Is Cloudflare's free tier really free forever?**
Yes. Choose the Free plan ($0/month) and skip adding a payment card. The free tier includes 100,000 Workers requests per day, while Verra only makes a handful of signaling handshakes per session.

**2. macOS says the app is from an unidentified developer or cannot be verified — why?**
To keep this open-source project 100% free without paid Apple notarization, binaries are ad-hoc signed. Running the one-line installer (`install.zsh`) in [Quick Start](#quick-start) automatically clears quarantine flags; if you downloaded the `.zip` manually, **Right-click → Open** once on first launch.

**3. Does Verra conflict with Clash, Surge, Shadowrocket, or other daily VPN apps?**
No. Verra does not require Tailscale or take over a local VPN tunnel, so it runs smoothly alongside your existing proxy/VPN apps.

**4. My iPad gets stuck connecting, times out, or fails on 5G hotspots / corporate / campus Wi-Fi — what should I check?**
- **Signaling unreachable**: If using the free `*.workers.dev` URL in Mainland China, make sure your VPN/proxy is active on **both Mac and iPad** (note: enabling Developer Mode reboots your iPad and turns off VPN until you toggle it back on), and confirm the Verra icon is online in your Mac's menu bar.
- **Direct connection times out on 5G hotspots / hotel or corporate Wi-Fi**: Strict symmetric NATs or firewalls can block direct WebRTC peer-to-peer links. Open **Step 2 (Cloudflare Relay)** in the Mac Setup Assistant, expand **Remote Boost: Configure Free TURN**, and follow the 3-step guide to create a free Cloudflare Realtime / Calls TURN key (**1 TB/month free traffic**, $0 for personal use) and verify it.

**5. macOS still asks for Screen Recording or Accessibility permission after reinstalling `Verra.app`?**
Open **System Settings → Privacy & Security** → **Screen & System Audio Recording** and **Accessibility**, select the old Verra entry, click **`-`** to remove it, then click **`+`** to re-add `/Applications/Verra.app`.

**6. How do I revoke an old iPad or completely uninstall Verra?**
- **Revoke a single iPad**: Remove it in Step 5 of the Setup Assistant or from the Mac menu bar (*Verra → Paired Devices*) — access is revoked immediately.
- **Full uninstall**: Quit and delete `/Applications/Verra.app`, then remove `~/Library/Application Support/Verra`, `~/Library/Caches/VerraSetup`, and `~/Library/Caches/VerraPadRenew`. If you enabled Xcode auto-renew, also run `ios/scripts/verra-ipad-renew.zsh uninstall`.

---

## Repository Structure & Building from Source

```text
verra/
├── crates/verra-host/   # macOS Rust host (ScreenCaptureKit, HiDPI virtual display, hardware encoding, input)
├── web/                 # Bilingual (EN / zh-CN) Web / PWA client for iPad & modern browsers
├── relay/               # Minimal Cloudflare Worker + Durable Object signaling relay (~285 lines)
├── ios/                 # Native iPadOS client VerraPad (SwiftUI + WebRTC) & Wi-Fi auto-renew scripts
├── assistant/           # Standalone native macOS Setup Assistant (Swift WKWebView + zero-dep Node backend)
├── scripts/             # Mac DMG packager, Relay deploy, Release bundle builder, and one-line installer
└── docs/                # Beginner installation guide, developer docs, and official AltStore source JSON
```

For building from source and manual developer deployment:
- [Developer Quick Start (Chinese)](docs/快速开始.md)
- [Native iPad Client & Auto-Renew Guide (Chinese)](ios/README.md)

---

## License & Acknowledgements

Licensed under the [MIT License](LICENSE). The macOS Rust host core and Web foundation evolved from the MIT-licensed open-source project **Glass v0.16.0** by Nathan Tarasiuk. Full third-party license notices are included in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
