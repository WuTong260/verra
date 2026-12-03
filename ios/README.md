# 澄镜 Verra 原生 iPad 客户端（阶段 B）

原生 SwiftUI + UIKit iPadOS 客户端，100% 兼容现有的 Mac 端 `/Applications/Verra.app` 与用户自托管的 Cloudflare Worker（例如 `https://verra.example.workers.dev`），针对 **无外接键盘 + Apple Pencil Pro** 做了专门优化：

- **真全屏无状态栏**：`prefersStatusBarHidden = true` + `prefersHomeIndicatorAutoHidden = true`，适配模式直接按 iPad 全物理像素创建 2× Retina 虚拟屏。
- **Apple Pencil Pro 原生支持**：悬停预览、240 Hz 压感、倾角、笔身旋转角（`rollAngle`）；轻捏笔身呼出/收起底部快捷胶囊，轻点两下触发右键。
- **无键盘友好操控**：一键唤起 iPadOS 软键盘（支持中文拼音/手写/听写直通），内置常用 macOS 组合键胶囊（`Esc`、`⌘C`、`⌘V`、`⌘Z`、`⌘Tab`、`⌘Space`、`⌃↑`、`⌘W`、`↵`、`⌫`）与「直点 / 触控板」双模式切换。
- **原生扫码与 Keychain 持久化**：直接扫 Mac 菜单栏「澄镜」的配对二维码，自动兑换并把 `--owner` 设备通行证加密存入 iOS 钥匙串，重启免密秒连。

---

## 1. 运行协议单元测试（无需连接 iPad）

```zsh
swift test --package-path verra/ios/Packages/VerraCore
```

---

## 2. 使用免费 Apple ID 安装到你的 iPad 真机

1. 用数据线将 iPad 连接到 Mac mini（首次需要在 iPad 上点击「信任此电脑」，并在 **设置 → 隐私与安全性 → 开发者模式** 中开启开发者模式）。
2. 在 Mac 上双击打开工程：`verra/ios/VerraPad/VerraPad.xcodeproj`。
3. 顶部菜单 **Xcode → Settings → Accounts**，点左下角 `+` 登录你的免费 Apple ID。
4. 在左侧点击 `VerraPad` 工程 → `TARGETS` 选 `VerraPad` → **Signing & Capabilities**：
   - 勾选 **Automatically manage signing**；
   - **Team** 选择你的 Personal Team；
   - 如果提示 Bundle Identifier 已被占用，将 `com.verra.ipad` 改为你专属的后缀（例如 `com.yourname.verra.ipad`）。
5. 顶部设备栏选择你的 iPad，点击 **▶ (Run)**。
6. 首次装好后，若 iPad 弹出「未受信任的开发者」，前往 iPad **设置 → 通用 → VPN 与设备管理**，信任你的 Apple ID 证书即可打开「澄镜」。
7. 在 Xcode 的 **Window → Devices and Simulators** 勾选你的 iPad 的 **Connect via network**，以后同 Wi-Fi 下即可自动无线续签（Keychain 配对数据不会丢失）。

---

## 3. 原生后台自动续签（免装 AltServer / 不交出 Apple ID 密码）

在常开 Mac mini 上运行一次以下命令即可安装 macOS `LaunchAgent`（`com.verra.ipad.autorenew`）：

```zsh
./verra/ios/scripts/verra-ipad-renew.zsh setup
```

工作机制：
- **纯苹果官方工具链**：使用 `xcodebuild -allowProvisioningUpdates` 静默向苹果拉取新 7 天描述文件，并用 `xcrun devicectl device install app` 经 Wi-Fi（或 USB）静默覆盖安装，100% 保留 iOS Keychain 里的 `--owner` 配对通行证。
- **自动避开 `~/Documents` TCC 限制**：`setup` 会把脚本与源码镜像至 `~/Library/Application Support/Verra/bin/` 与 `~/Library/Caches/VerraPadRenew/`，后台轮询不弹权限框、重启 Mac 后缓存不丢失。
- **智能省电与低余量提醒**：每 30 分钟检查一次，剩余有效期低于 **3.5 天（84 小时）** 且检测到 iPad 在家庭 Wi-Fi 在线时自动续签并发送 macOS 通知；若不足 24 小时仍离线则提醒你亮屏连一次家庭 Wi-Fi。

常用管理命令：

```zsh
# 查看自动续签守护状态、iPad 实时在线态与剩余有效期
./verra/ios/scripts/verra-ipad-renew.zsh status

# iPad 在线时立即强制续签并静默推送一次
./verra/ios/scripts/verra-ipad-renew.zsh run --force

# 修改了 VerraPad 源码后，将最新代码同步到自动续签缓存
./verra/ios/scripts/verra-ipad-renew.zsh sync

# 停用并移除自动续签守护任务
./verra/ios/scripts/verra-ipad-renew.zsh uninstall
```
