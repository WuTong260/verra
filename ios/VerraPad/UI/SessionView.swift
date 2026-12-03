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
                    Text("澄镜")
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
                    Label("键盘", systemImage: keyboardActive ? "keyboard.chevron.compact.down" : "keyboard")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(keyboardActive ? .cyan : .white)

                Button {
                    controller.setTouchMode(controller.touchMode == .direct ? .trackpad : .direct)
                } label: {
                    Label(
                        controller.touchMode == .direct ? "直点" : "触控板",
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
                    Label("粘贴", systemImage: "doc.on.clipboard")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)

                Button {
                    showSettings = true
                } label: {
                    Label("显示", systemImage: "display")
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

    private var hudPill: some View {
        let route = controller.usingRelay == true ? "中继" : "直连"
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
                    Text("上次错误：\(detail)")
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
                Button("返回重新配对") {
                    controller.stop()
                    onDisconnect()
                }
                .buttonStyle(.borderedProminent)
            case .connected:
                EmptyView()
            }

            if case .reconnecting = controller.phase {
                HStack(spacing: 12) {
                    Button("立即重试") { controller.retryNow() }
                        .buttonStyle(.borderedProminent)
                    Button("断开返回") {
                        controller.stop()
                        onDisconnect()
                    }
                    .buttonStyle(.bordered)
                }
            } else if case .connecting = controller.phase {
                Button("取消") {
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
                Section("显示模式") {
                    Picker("显示模式", selection: Binding(
                        get: { controller.displayMode },
                        set: { controller.setDisplayMode($0) }
                    )) {
                        Text("适配本机满屏（会暂关 Mac 显示器）").tag(DisplayMode.fit)
                        Text("镜像 Mac 主显示器").tag(DisplayMode.mirror)
                        Text("作为 Mac 第二块扩展屏").tag(DisplayMode.extend)
                    }
                    .pickerStyle(.inline)
                }

                Section("触控与 Apple Pencil Pro") {
                    Picker("手指触控模式", selection: Binding(
                        get: { controller.touchMode },
                        set: { controller.setTouchMode($0) }
                    )) {
                        Text("直点触控（指哪点哪，长按右键）").tag(TouchMode.direct)
                        Text("虚拟触控板（单指移动指针，双指右键）").tag(TouchMode.trackpad)
                    }
                    .pickerStyle(.inline)

                    Text("Apple Pencil Pro 始终支持悬停预览、240 Hz 压感、倾角与笔身旋转；轻捏笔身可随时呼出/收起底部快捷栏，轻点两下触发右键。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("工具") {
                    Toggle("显示实时延迟信息 (HUD)", isOn: Binding(
                        get: { controller.showHUD },
                        set: { _ in controller.toggleHUD() }
                    ))
                    Button("仅同步 iPad 剪贴板到 Mac（不自动粘贴）") {
                        controller.pushClipboardToMac(paste: false)
                    }
                }
            }
            .navigationTitle("显示与操控设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showSettings = false }
                }
            }
        }
    }
}
