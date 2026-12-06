import SwiftUI
import VerraCore

struct HostListView: View {
    let library: HostLibrary
    let onConnect: (PairedHost, String?) -> Void

    @State private var showScanner = false
    @State private var showPasteSheet = false
    @State private var showAbout = false
    @State private var pastedInput = ""
    @State private var errorAlert: String?

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.05, green: 0.06, blue: 0.08).ignoresSafeArea()

                if library.hosts.isEmpty {
                    emptyState
                } else {
                    hostGrid
                }
            }
            .navigationTitle(VerraL10n.tr("澄镜 Verra", "Verra"))
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Task { await library.refreshOnlineStatus() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(library.isRefreshing)

                    Button {
                        showPasteSheet = true
                    } label: {
                        Label(VerraL10n.tr("粘贴链接", "Paste Link"), systemImage: "link")
                    }

                    Button {
                        showScanner = true
                    } label: {
                        Label(VerraL10n.tr("扫码配对", "Scan QR"), systemImage: "qrcode.viewfinder")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        showAbout = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                }
            }
            .task {
                await library.refreshOnlineStatus()
            }
            .sheet(isPresented: $showScanner) {
                QRScannerSheet(
                    onScanned: { code in
                        showScanner = false
                        handlePairingString(code)
                    },
                    onManualPaste: {
                        showScanner = false
                        showPasteSheet = true
                    }
                )
            }
            .sheet(isPresented: $showPasteSheet) {
                pastePairingSheet
            }
            .sheet(isPresented: $showAbout) {
                aboutSheet
            }
            .alert(VerraL10n.tr("配对提示", "Pairing"), isPresented: Binding(
                get: { errorAlert != nil },
                set: { if !$0 { errorAlert = nil } }
            )) {
                Button(VerraL10n.tr("好", "OK"), role: .cancel) {}
            } message: {
                Text(errorAlert ?? "")
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Image(systemName: "display.and.arrow.down")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.cyan)

            Text(VerraL10n.tr("配对你的第一台 Mac", "Pair Your First Mac"))
                .font(.title2.bold())

            Text(VerraL10n.tr(
                "在 Mac 顶部菜单栏打开「澄镜」，点击「配对 iPad」生成二维码，用下方按钮扫码即可一键连接并加密保存到钥匙串。",
                "Open Verra from your Mac's menu bar, create a pairing QR code, and scan below to connect and save securely in Keychain."
            ))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            HStack(spacing: 14) {
                Button {
                    showScanner = true
                } label: {
                    Label(VerraL10n.tr("扫描 Mac 二维码", "Scan Mac QR Code"), systemImage: "qrcode.viewfinder")
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    showPasteSheet = true
                } label: {
                    Label(VerraL10n.tr("粘贴配对链接", "Paste Pairing Link"), systemImage: "doc.on.clipboard")
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .padding(32)
    }

    private var hostGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280, maximum: 380), spacing: 16)], spacing: 16) {
                ForEach(library.hosts) { host in
                    hostCard(host)
                }
            }
            .padding(24)
        }
    }

    private func hostCard(_ host: PairedHost) -> some View {
        let online = library.onlineStatus[host.id]
        return Button {
            onConnect(host, nil)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "desktopcomputer")
                        .font(.title2)
                        .foregroundStyle(.cyan)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(host.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(host.relayURL.host ?? host.relayURL.absoluteString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(online == true ? Color.green : (online == false ? Color.gray : Color.orange))
                            .frame(width: 8, height: 8)
                        Text(online == true ? VerraL10n.tr("在线", "Online") : (online == false ? VerraL10n.tr("离线", "Offline") : VerraL10n.tr("检测中", "Checking")))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Divider().opacity(0.3)

                HStack {
                    Label(
                        host.pass != nil ? VerraL10n.tr("已授权免密直连", "Paired & Ready") : VerraL10n.tr("待完成首次配对", "Pairing Pending"),
                        systemImage: host.pass != nil ? "checkmark.shield.fill" : "key.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(host.pass != nil ? .green : .orange)
                    Spacer()
                    Text(displayModeLabel(host.preferredDisplayMode))
                        .font(.caption2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
            }
            .padding(18)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.1), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                library.remove(id: host.id)
            } label: {
                Label(VerraL10n.tr("删除此 Mac", "Remove Mac"), systemImage: "trash")
            }
        }
    }

    private var pastePairingSheet: some View {
        NavigationStack {
            Form {
                Section(VerraL10n.tr("从 Mac 端复制的配对链接", "Pairing Link from Mac")) {
                    TextField("https://verra.xxx.workers.dev/app/?r=...#l=...", text: $pastedInput, axis: .vertical)
                        .lineLimit(3...6)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    Button {
                        if let clip = UIPasteboard.general.string {
                            pastedInput = clip
                        }
                    } label: {
                        Label(VerraL10n.tr("从剪贴板填入", "Paste from Clipboard"), systemImage: "doc.on.clipboard")
                    }
                }
            }
            .navigationTitle(VerraL10n.tr("粘贴配对链接", "Paste Pairing Link"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(VerraL10n.tr("取消", "Cancel")) { showPasteSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(VerraL10n.tr("连接", "Connect")) {
                        let raw = pastedInput
                        pastedInput = ""
                        showPasteSheet = false
                        handlePairingString(raw)
                    }
                    .disabled(pastedInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var aboutSheet: some View {
        NavigationStack {
            List {
                Section(VerraL10n.tr("关于澄镜 Verra", "About Verra")) {
                    LabeledContent(VerraL10n.tr("版本", "Version"), value: VerraL10n.tr("0.17.0 (原生 iPad 客户端)", "0.17.0 (Native iPad Client)"))
                    LabeledContent("Bundle ID", value: "com.verra.ipad")
                    LabeledContent(VerraL10n.tr("协议兼容", "Protocol"), value: "verra-proto / WebRTC H.264 RTP")
                }
                Section(VerraL10n.tr("开源致谢", "Open Source")) {
                    Text(VerraL10n.tr(
                        "澄镜 (Verra) 通信协议与主机架构基于 Glass (MIT License, Copyright (c) 2026 Nathan Tarasiuk) 演进，原生 iPad 客户端独立编写，支持无状态栏真全屏与 Apple Pencil Pro 原生交互。",
                        "Verra's protocol and host architecture build on Glass (MIT License, Copyright (c) 2026 Nathan Tarasiuk). The native iPad client is written from scratch for true status-bar-free fullscreen and Apple Pencil Pro support."
                    ))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(VerraL10n.tr("关于澄镜", "About Verra"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(VerraL10n.tr("完成", "Done")) { showAbout = false }
                }
            }
        }
    }

    private func handlePairingString(_ raw: String) {
        do {
            let (host, linkCode) = try library.parseAndPrepareHost(from: raw)
            onConnect(host, linkCode)
        } catch {
            errorAlert = error.localizedDescription
        }
    }

    private func displayModeLabel(_ mode: DisplayMode) -> String {
        switch mode {
        case .fit: return VerraL10n.tr("适配满屏", "Fit iPad")
        case .mirror: return VerraL10n.tr("镜像主屏", "Mirror")
        case .extend: return VerraL10n.tr("扩展副屏", "Extend")
        }
    }
}
