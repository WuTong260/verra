import SwiftUI
import VerraCore

/// Edge-to-edge remote desktop view with a collapsible floating control capsule
/// tailored for keyboard-less iPad + Apple Pencil Pro workflow.
struct SessionView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller: SessionController
    @State private var keyboardActive = false
    @State private var showControls = false
    @State private var showSettings = false
    let onDisconnect: () -> Void

    init(
        host: PairedHost,
        initialLinkCode: String?,
        library: HostLibrary,
        onDisconnect: @escaping () -> Void
    ) {
        self._controller = State(initialValue: SessionController(
            host: host,
            initialLinkCode: initialLinkCode,
            library: library
        ))
        self.onDisconnect = onDisconnect
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            FullscreenCanvasRepresentable(
                controller: controller,
                videoTrack: controller.videoTrack,
                touchMode: controller.touchMode,
                keyboardActive: $keyboardActive,
                onPencilSqueeze: {
                    withAnimation(.spring(duration: 0.22)) {
                        showControls.toggle()
                    }
                }
            )
            .ignoresSafeArea()

            // Connection status overlay when not yet streaming
            if controller.phase != .connected {
                statusOverlay
            }

            // Optional compact latency HUD (top-left)
            if controller.showHUD && controller.phase == .connected {
                VStack {
                    HStack {
                        hudPill
                        Spacer()
                    }
                    .padding(14)
                    Spacer()
                }
            }

            // Toast notifications
            if let toast = controller.toastMessage {
                VStack {
                    Text(toast)
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.top, 16)
                    Spacer()
                }
                .transition(.opacity)
            }

            // Floating edge capsule + expandable shortcut & tool bar
            VStack {
                Spacer()
                if showControls {
                    expandedControlBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    collapsedEdgeHandle
                }
            }
            .padding(.bottom, 10)
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear { controller.start() }
        .onDisappear { controller.stop() }
        .onChange(of: scenePhase) { _, newPhase in
            controller.setSceneActive(newPhase == .active)
        }
        .sheet(isPresented: $showSettings) {
            settingsSheet
        }
    }

    private var collapsedEdgeHandle: some View {
        HStack {
            Spacer()
            Button {
                withAnimation(.spring(duration: 0.22)) {
                    showControls = true
                }
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(controller.phase == .connected ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(VerraL10n.tr("澄镜", "Verra"))
                        .font(.caption2.weight(.semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
                .opacity(0.45)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 14)
        }
    }

    private var expandedControlBar: some View {
        VStack(spacing: 8) {
            // Row 1: One-tap macOS shortcuts for keyboard-less iPad
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MacShortcut.presets) { shortcut in
                        Button {
                            controller.sendShortcut(shortcut)
                        } label: {
                            Text(shortcut.badge)
                                .font(.caption.monospaced().weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }

            // Row 2: Core actions
            HStack(spacing: 10) {
                Button {
                    keyboardActive.toggle()
                } label: {
                    Label(VerraL10n.tr("键盘", "Keyboard"), systemImage: keyboardActive ? "keyboard.chevron.compact.down" : "keyboard")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(keyboardActive ? .cyan : .white)

                Button {
                    controller.setTouchMode(controller.touchMode == .direct ? .trackpad : .direct)
                } label: {
                    Label(
                        controller.touchMode == .direct ? VerraL10n.tr("直点", "Direct") : VerraL10n.tr("触控板", "Trackpad"),
                        systemImage: controller.touchMode == .direct ? "hand.tap" : "rectangle.and.hand.point.up.left"
                    )
                    .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)

                Button {
                    controller.toggleAudio()
                } label: {
                    Image(systemName: controller.audioEnabled ? "speaker.wave.2.fill" : "speaker.slash")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(controller.audioEnabled ? .cyan : .white)

                Button {
                    controller.pushClipboardToMac(paste: true)
                } label: {
                    Label(VerraL10n.tr("粘贴", "Paste"), systemImage: "doc.on.clipboard")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)

                if controller.hasMultipleDisplays {
                    displaySwitcherControl
                }

                Button {
                    showSettings = true
                } label: {
                    Label(VerraL10n.tr("显示", "Display"), systemImage: "display")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    controller.stop()
                    onDisconnect()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.bordered)

                Button {
                    withAnimation(.spring(duration: 0.22)) {
                        showControls = false
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 12)
        }
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private var displaySwitcherControl: some View {
        let sorted = controller.sortedDisplays
        let currentNum = (controller.activeDisplayIndex ?? 0) + 1
        let total = sorted.count
        let badge = VerraL10n.tr("屏 \(currentNum)/\(total)", "Display \(currentNum)/\(total)")

        if total == 2 {
            Menu {
                displayMenuItems(sorted)
            } label: {
                Label(badge, systemImage: "rectangle.on.rectangle")
                    .font(.caption.weight(.medium))
            } primaryAction: {
                controller.cycleNextDisplay()
            }
            .buttonStyle(.bordered)
            .tint(.cyan)
        } else {
            Menu {
                displayMenuItems(sorted)
                Divider()
                Button {
                    controller.cycleNextDisplay()
                } label: {
                    Label(VerraL10n.tr("切换下一屏", "Next Display"), systemImage: "arrow.triangle.2.circlepath")
                }
            } label: {
                Label(badge, systemImage: "rectangle.on.rectangle")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .tint(.cyan)
        }
    }

    @ViewBuilder
    private func displayMenuItems(_ sorted: [DisplayInfo]) -> some View {
        ForEach(sorted) { display in
            let title = "\(DisplayPickerHelper.label(for: display, in: sorted)) (\(DisplayPickerHelper.resolutionText(for: display)))"
            Button {
                controller.selectDisplay(display.id)
            } label: {
                if display.id == controller.activeDisplayId {
                    Label(title, systemImage: "checkmark")
                } else {
                    Text(title)
                }
            }
        }
    }

    private var hudPill: some View {
        let route = controller.usingRelay == true ? VerraL10n.tr("中继", "Relay") : VerraL10n.tr("直连", "Direct")
        return Text(String(
            format: "%.0f fps | %.1f Mb/s | RTT %.0f ms | %@",
            controller.fps, controller.mbps, controller.rttMs, route
        ))
        .font(.caption2.monospaced())
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private var statusOverlay: some View {
        VStack(spacing: 16) {
            switch controller.phase {
            case let .connecting(text), let .reconnecting(text):
                ProgressView()
                    .tint(.cyan)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                if let detail = controller.lastErrorDetail, detail != text {
                    Text(VerraL10n.tr("上次错误：\(detail)", "Last error: \(detail)"))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }
            case let .waitingApproval(text):
                Image(systemName: "person.badge.key.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.cyan)
                Text(text)
                    .font(.subheadline)
            case let .denied(text):
                Image(systemName: "lock.slash.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.orange)
                Text(text)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                Button(VerraL10n.tr("返回重新配对", "Back to Pair Again")) {
                    controller.stop()
                    onDisconnect()
                }
                .buttonStyle(.borderedProminent)
            case .connected:
                EmptyView()
            }

            if case .reconnecting = controller.phase {
                HStack(spacing: 12) {
                    Button(VerraL10n.tr("立即重试", "Retry Now")) { controller.retryNow() }
                        .buttonStyle(.borderedProminent)
                    Button(VerraL10n.tr("断开返回", "Disconnect")) {
                        controller.stop()
                        onDisconnect()
                    }
                    .buttonStyle(.bordered)
                }
            } else if case .connecting = controller.phase {
                Button(VerraL10n.tr("取消", "Cancel")) {
                    controller.stop()
                    onDisconnect()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .frame(maxWidth: 360)
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section(VerraL10n.tr("显示模式", "Display Mode")) {
                    Picker(VerraL10n.tr("显示模式", "Display Mode"), selection: Binding(
                        get: { controller.displayMode },
                        set: { controller.setDisplayMode($0) }
                    )) {
                        Text(VerraL10n.tr("适配本机满屏（会暂关 Mac 显示器）", "Fit iPad Screen (blanks Mac display)")).tag(DisplayMode.fit)
                        Text(VerraL10n.tr("镜像 Mac 主显示器", "Mirror Mac Main Display")).tag(DisplayMode.mirror)
                        Text(VerraL10n.tr("作为 Mac 第二块扩展屏", "Extend as Second Display")).tag(DisplayMode.extend)
                    }
                    .pickerStyle(.inline)
                }

                if controller.hasMultipleDisplays {
                    Section(VerraL10n.tr("选择显示器", "Select Display")) {
                        let sorted = controller.sortedDisplays
                        ForEach(sorted) { display in
                            Button {
                                controller.selectDisplay(display.id)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: display.builtin ? "laptopcomputer" : "display")
                                        .foregroundStyle(display.id == controller.activeDisplayId ? .cyan : .secondary)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(DisplayPickerHelper.label(for: display, in: sorted))
                                            .foregroundStyle(.primary)
                                        Text(DisplayPickerHelper.detailText(for: display))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if display.id == controller.activeDisplayId {
                                        Image(systemName: "checkmark")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(.cyan)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section(VerraL10n.tr("触控与 Apple Pencil Pro", "Touch & Apple Pencil Pro")) {
                    Picker(VerraL10n.tr("手指触控模式", "Touch Mode"), selection: Binding(
                        get: { controller.touchMode },
                        set: { controller.setTouchMode($0) }
                    )) {
                        Text(VerraL10n.tr("直点触控（指哪点哪，长按右键）", "Direct Touch (tap to click, long-press right-click)")).tag(TouchMode.direct)
                        Text(VerraL10n.tr("虚拟触控板（单指移动指针，双指右键）", "Virtual Trackpad (1-finger move, 2-finger right-click)")).tag(TouchMode.trackpad)
                    }
                    .pickerStyle(.inline)

                    Text(VerraL10n.tr(
                        "Apple Pencil Pro 始终支持悬停预览、240 Hz 压感、倾角与笔身旋转；轻捏笔身可随时呼出/收起底部快捷栏，轻点两下触发右键。",
                        "Apple Pencil Pro always supports hover preview, 240 Hz pressure, tilt, and barrel roll. Squeeze to toggle the shortcut bar; double-tap to right-click."
                    ))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section(VerraL10n.tr("工具", "Tools")) {
                    Toggle(VerraL10n.tr("显示实时延迟信息 (HUD)", "Show Live Stats HUD"), isOn: Binding(
                        get: { controller.showHUD },
                        set: { _ in controller.toggleHUD() }
                    ))
                    Button(VerraL10n.tr("仅同步 iPad 剪贴板到 Mac（不自动粘贴）", "Sync iPad Clipboard to Mac (No Paste)")) {
                        controller.pushClipboardToMac(paste: false)
                    }
                }
            }
            .navigationTitle(VerraL10n.tr("显示与操控设置", "Display & Input Settings"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(VerraL10n.tr("完成", "Done")) { showSettings = false }
                }
            }
        }
    }
}
