import Foundation
import Network
import UIKit
import VerraCore
import WebRTC

enum SessionPhase: Equatable {
    case connecting(String)
    case connected
    case waitingApproval(String)
    case denied(String)
    case reconnecting(String)
}

/// Top-level session coordinator driving reconnection, 500 ms ping / 3 s silence watchdog,
/// network path recovery (`NWPathMonitor`), Keychain pass persistence, display fit/extend
/// adaptation, audio playback, clipboard sync, and cursor shape caching.
@MainActor
@Observable
final class SessionController {
    private(set) var host: PairedHost
    private let library: HostLibrary
    private var linkCode: String?

    private(set) var phase: SessionPhase = .connecting(VerraL10n.tr("正在连接中继服务…", "Connecting to relay…"))
    private(set) var videoTrack: RTCVideoTrack?
    private(set) var displays: [DisplayInfo] = []
    private(set) var streams: [DisplayInfo] = []
    private(set) var features = HostFeatures()
    private(set) var perms: HostPerms?
    private(set) var displayMode: DisplayMode
    private(set) var touchMode: TouchMode
    private(set) var audioEnabled = false
    private(set) var showHUD = false
    private(set) var toastMessage: String?
    private(set) var lastErrorDetail: String?

    // Live telemetry
    private(set) var rttMs: Double = 0
    private(set) var fps: Double = 0
    private(set) var mbps: Double = 0
    private(set) var usingRelay: Bool?

    // Hardware cursor state
    private(set) var cursorPos: CursorPos?
    private(set) var cursorImages: [UInt32: (image: UIImage, hx: CGFloat, hy: CGFloat, scale: CGFloat)] = [:]
    var onVideoTrackUpdated: ((RTCVideoTrack?) -> Void)?
    var onCursorUpdated: ((CursorPos?, [UInt32: (image: UIImage, hx: CGFloat, hy: CGFloat, scale: CGFloat)]) -> Void)?
    var onLayoutUpdated: ((DisplayInfo?) -> Void)?

    var sortedDisplays: [DisplayInfo] {
        DisplayPickerHelper.sortedDisplays(displays)
    }

    var hasMultipleDisplays: Bool {
        displays.count > 1
    }

    var activeDisplayId: UInt32? {
        DisplayPickerHelper.activeDisplayId(displays: displays, streams: streams)
    }

    var activeDisplayIndex: Int? {
        guard let activeId = activeDisplayId else { return nil }
        return sortedDisplays.firstIndex(where: { $0.id == activeId })
    }

    private var rtcSession: WebRTCSession?
    private var audioPlayer = VerraAudioPlayer()
    private var clockSync = ClockSync()
    private var pathMonitor: NWPathMonitor?
    private var loopTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var statsTask: Task<Void, Never>?
    private var resizeDebounceTask: Task<Void, Never>?
    private var lastDatagramTime: TimeInterval = 0
    private var lastSentFitSize: PixelSize?
    private var lastSentRefreshHz: Double = 0
    private var currentCanvasPixelSize: CGSize = .zero
    private var isStopped = false
    private var isForeground = true

    init(host: PairedHost, initialLinkCode: String?, library: HostLibrary) {
        self.host = host
        self.linkCode = initialLinkCode
        self.library = library
        self.displayMode = host.preferredDisplayMode
        self.touchMode = host.preferredTouchMode
    }

    func start() {
        isStopped = false
        startNetworkMonitor()
        loopTask?.cancel()
        loopTask = Task { [weak self] in
            await self?.runConnectionLoop()
        }
    }

    func stop() {
        isStopped = true
        resizeDebounceTask?.cancel()
        pingTask?.cancel()
        statsTask?.cancel()
        loopTask?.cancel()
        pathMonitor?.cancel()
        pathMonitor = nil
        if displayMode == .fit {
            rtcSession?.sendControl(.fit(size: nil))
        } else if displayMode == .extend {
            rtcSession?.sendControl(.extend(size: nil, hidpi: true))
        }
        audioPlayer.stop()
        rtcSession?.close()
        rtcSession = nil
        videoTrack = nil
        onVideoTrackUpdated?(nil)
    }

    func setSceneActive(_ active: Bool) {
        guard active != isForeground else { return }
        isForeground = active
        if active {
            rtcSession?.sendControl(.video(on: true))
            if audioEnabled { audioPlayer.start() }
            let now = ProcessInfo.processInfo.systemUptime
            if rtcSession != nil && lastDatagramTime > 0 && (now - lastDatagramTime) > 2.5 {
                forceReconnect(reason: VerraL10n.tr("恢复前台，正在重连…", "Resuming session, reconnecting…"))
            }
        } else {
            rtcSession?.sendControl(.video(on: false))
            audioPlayer.stop()
        }
    }

    func updateCanvasSize(pointsSize: CGSize, scale: CGFloat) {
        let px = CGSize(width: pointsSize.width * scale, height: pointsSize.height * scale)
        guard px.width > 0, px.height > 0 else { return }
        currentCanvasPixelSize = px
        scheduleDisplayModeSync(debounced: true)
    }

    func setDisplayMode(_ mode: DisplayMode) {
        let previous = displayMode
        displayMode = mode
        host.preferredDisplayMode = mode
        library.upsert(host)
        lastSentFitSize = nil

        if previous == .fit && mode != .fit {
            rtcSession?.sendControl(.fit(size: nil))
        } else if previous == .extend && mode != .extend {
            rtcSession?.sendControl(.extend(size: nil, hidpi: true))
        }
        scheduleDisplayModeSync(debounced: false)
    }

    func selectDisplay(_ id: UInt32) {
        guard let session = rtcSession else { return }
        let sorted = sortedDisplays
        guard let target = sorted.first(where: { $0.id == id }) else { return }

        // Avoid conflicting with virtual fit display (which blanks physical monitors):
        // smoothly return to mirror mode before switching to the chosen physical display.
        if displayMode == .fit {
            displayMode = .mirror
            host.preferredDisplayMode = .mirror
            library.upsert(host)
            lastSentFitSize = nil
            session.sendControl(.fit(size: nil))
        }

        session.sendControl(.selectDisplay(id: id))
        if currentCanvasPixelSize.width > 0, currentCanvasPixelSize.height > 0 {
            session.sendControl(.viewport(streams: [[
                UInt32(currentCanvasPixelSize.width.rounded()),
                UInt32(currentCanvasPixelSize.height.rounded()),
            ]]))
        }
        showToast(DisplayPickerHelper.switchedToast(for: target, in: sorted))
    }

    func cycleNextDisplay() {
        guard let nextId = DisplayPickerHelper.nextDisplayId(
            displays: displays,
            currentStreamId: activeDisplayId
        ) else { return }
        selectDisplay(nextId)
    }

    func setTouchMode(_ mode: TouchMode) {
        touchMode = mode
        host.preferredTouchMode = mode
        library.upsert(host)
        rtcSession?.sendControl(.localCursor(on: mode == .trackpad || features.cursor))
    }

    func toggleAudio() {
        audioEnabled.toggle()
        if audioEnabled {
            audioPlayer.start()
        } else {
            audioPlayer.stop()
        }
        rtcSession?.sendControl(.audio(on: audioEnabled))
    }

    func toggleHUD() {
        showHUD.toggle()
    }

    func pushClipboardToMac(paste: Bool = false) {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            showToast(VerraL10n.tr("iPad 剪贴板为空", "iPad clipboard is empty"))
            return
        }
        rtcSession?.sendControl(.clipboard(text: text, html: nil, paste: paste))
        showToast(paste ? VerraL10n.tr("已发送并粘贴到 Mac", "Sent & pasted to Mac") : VerraL10n.tr("已同步剪贴板到 Mac", "Clipboard synced to Mac"))
    }

    func sendInput(_ event: InputEvent) {
        rtcSession?.sendInput(event)
    }

    func sendInputs(_ events: [InputEvent]) {
        rtcSession?.sendInputs(events)
    }

    func sendShortcut(_ shortcut: MacShortcut) {
        rtcSession?.sendInputs(shortcut.inputEvents())
    }

    func sendText(_ text: String) {
        let events = InputEvent.textEvents(for: text)
        if !events.isEmpty {
            rtcSession?.sendInputs(events)
        }
    }

    func retryNow() {
        forceReconnect(reason: VerraL10n.tr("正在重新连接…", "Reconnecting…"))
    }

    // MARK: - Connection Loop

    private func runConnectionLoop() async {
        var delayNs: UInt64 = 2_000_000_000
        while !isStopped && !Task.isCancelled {
            phase = .connecting(VerraL10n.tr("正在连接 \(host.name)…", "Connecting to \(host.name)…"))
            let session = WebRTCSession(relayURL: host.relayURL, hostKey: host.hostKey)
            session.delegate = self
            self.rtcSession = session
            self.clockSync.reset()
            self.lastSentFitSize = nil
            self.lastSentRefreshHz = 0
            self.lastDatagramTime = ProcessInfo.processInfo.systemUptime

            do {
                try await session.connect()
                lastErrorDetail = nil
                delayNs = 2_000_000_000
                startBackgroundTimers()
                await waitUntilSessionEnds(session)
            } catch {
                if !isStopped {
                    let message = Self.diagnosticMessage(for: error)
                    lastErrorDetail = message
                    phase = .reconnecting(message)
                }
            }

            stopBackgroundTimers()
            session.close()
            if self.rtcSession === session {
                self.rtcSession = nil
            }
            self.videoTrack = nil

            if isStopped || Task.isCancelled { break }
            if case .denied = phase { break }

            try? await Task.sleep(nanoseconds: delayNs)
            delayNs = min(delayNs * 2, 6_000_000_000)
        }
    }

    private var sessionEndContinuation: CheckedContinuation<Void, Never>?

    private func waitUntilSessionEnds(_ session: WebRTCSession) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            if self.rtcSession !== session || isStopped {
                cont.resume()
                return
            }
            self.sessionEndContinuation = cont
        }
    }

    private func endCurrentSession(statusText: String?) {
        if let statusText, !isStopped {
            phase = .reconnecting(statusText)
        }
        if let cont = sessionEndContinuation {
            sessionEndContinuation = nil
            cont.resume()
        }
    }

    private func forceReconnect(reason: String) {
        rtcSession?.close()
        endCurrentSession(statusText: reason)
    }

    private func startBackgroundTimers() {
        stopBackgroundTimers()

        pingTask = Task { [weak self] in
            while let self, !Task.isCancelled, !self.isStopped {
                let nowMs = ProcessInfo.processInfo.systemUptime * 1000.0
                self.rtcSession?.sendDatagram(DatagramCodec.ping(clientMs: nowMs))
                let silence = ProcessInfo.processInfo.systemUptime - self.lastDatagramTime
                if self.phase == .connected && silence > 3.5 {
                    self.forceReconnect(reason: VerraL10n.tr("连接超时，正在重连…", "Connection timed out, reconnecting…"))
                    break
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }

        statsTask = Task { [weak self] in
            while let self, !Task.isCancelled, !self.isStopped {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if let snap = await self.rtcSession?.fetchStats() {
                    self.fps = snap.fps
                    self.mbps = snap.mbps
                    if let r = snap.rttMs { self.rttMs = r }
                    self.usingRelay = snap.usingRelay
                }
            }
        }
    }

    private func stopBackgroundTimers() {
        pingTask?.cancel()
        pingTask = nil
        statsTask?.cancel()
        statsTask = nil
    }

    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        var lastStatus: NWPath.Status?
        var lastInterfaceTypes: Set<NWInterface.InterfaceType> = []
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                guard let self, !self.isStopped else { return }
                let types = Set(path.availableInterfaces.map(\.type))
                if let prev = lastStatus, prev == .satisfied, path.status == .satisfied, types != lastInterfaceTypes {
                    self.forceReconnect(reason: VerraL10n.tr("网络切换，正在重连…", "Network changed, reconnecting…"))
                }
                lastStatus = path.status
                lastInterfaceTypes = types
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.verra.ipad.netmonitor"))
        self.pathMonitor = monitor
    }

    private func scheduleDisplayModeSync(debounced: Bool) {
        resizeDebounceTask?.cancel()
        resizeDebounceTask = Task { [weak self] in
            if debounced {
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            guard let self, !Task.isCancelled, self.phase == .connected else { return }
            self.applyCurrentDisplayMode()
        }
    }

    private func applyCurrentDisplayMode() {
        guard let session = rtcSession else { return }
        let px = currentCanvasPixelSize
        guard px.width > 0, px.height > 0 else { return }

        let maxHz = max(60.0, Double(UIScreen.main.maximumFramesPerSecond))
        if maxHz != lastSentRefreshHz {
            lastSentRefreshHz = maxHz
            session.sendControl(.refresh(hz: maxHz))
        }

        switch displayMode {
        case .fit:
            guard features.fit, let fitSize = DisplayGeometry.fitArea(widthPx: px.width, heightPx: px.height) else {
                return
            }
            if fitSize != lastSentFitSize {
                lastSentFitSize = fitSize
                session.sendControl(.fit(size: fitSize.array))
            }
        case .extend:
            guard features.extend, let extSize = DisplayGeometry.fitArea(widthPx: px.width, heightPx: px.height) else {
                return
            }
            if extSize != lastSentFitSize {
                lastSentFitSize = extSize
                session.sendControl(.extend(size: extSize.array, hidpi: UIScreen.main.scale >= 1.5))
            }
        case .mirror:
            session.sendControl(.viewport(streams: [[UInt32(px.width.rounded()), UInt32(px.height.rounded())]]))
        }
    }

    private func showToast(_ text: String) {
        toastMessage = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if self?.toastMessage == text {
                self?.toastMessage = nil
            }
        }
    }

    private static func diagnosticMessage(for error: Error) -> String {
        if let sigError = error as? SignalingError {
            return sigError.localizedDescription
        }
        if error is URLError {
            return SignalingError.signalingUnreachable.localizedDescription
        }
        return error.localizedDescription
    }
}

extension SessionController: WebRTCSessionDelegate {
    nonisolated func webrtcDidUpdateStage(_ text: String) {
        Task { @MainActor [weak self] in
            guard let self, self.phase != .connected else { return }
            self.phase = .connecting(text)
        }
    }

    nonisolated func webrtcDidOpen() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.phase = .connecting(VerraL10n.tr("正在验证设备通行证…", "Verifying device pass…"))
            self.lastDatagramTime = ProcessInfo.processInfo.systemUptime
            let deviceLabel = VerraL10n.tr("澄镜 \(UIDevice.current.model)", "Verra \(UIDevice.current.model)")
            self.rtcSession?.sendControl(.hello(
                token: nil,
                link: self.linkCode,
                pass: self.host.pass,
                device: deviceLabel,
                codecs: ["h264", "opus", "nack"],
                ua: "VerraPad/0.18.0 (iPadOS \(UIDevice.current.systemVersion))",
                cursor: true,
                acks: true
            ))
            if !self.isForeground {
                self.rtcSession?.sendControl(.video(on: false))
            }
        }
    }

    nonisolated func webrtcDidReceiveControl(_ message: ServerControlMsg) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.lastDatagramTime = ProcessInfo.processInfo.systemUptime
            switch message {
            case let .pass(newPass, expires, _):
                self.host.pass = newPass
                self.host.passExpires = expires
                self.linkCode = nil
                self.library.upsert(self.host)

            case let .welcome(welcome):
                self.displays = welcome.displays
                self.streams = welcome.streams
                self.features = welcome.features
                self.perms = welcome.perms
                if !welcome.computer.isEmpty {
                    self.host.name = welcome.computer
                }
                self.host.lastConnectedAt = Date()
                self.library.upsert(self.host)
                self.phase = .connected
                self.onLayoutUpdated?(welcome.streams.first)
                self.applyCurrentDisplayMode()
                if self.audioEnabled {
                    self.audioPlayer.start()
                    self.rtcSession?.sendControl(.audio(on: true))
                }

            case let .layout(streams, displays):
                self.streams = streams
                if let displays { self.displays = displays }
                self.cursorPos = nil
                self.onLayoutUpdated?(streams.first)
                self.onCursorUpdated?(nil, self.cursorImages)

            case let .waiting(msg):
                self.phase = .waitingApproval(msg)

            case let .denied(msg, _):
                self.phase = .denied(msg)
                self.endCurrentSession(statusText: nil)

            case let .error(msg):
                if msg == "unauthorized" {
                    self.host.pass = nil
                    self.library.upsert(self.host)
                    self.phase = .denied(VerraL10n.tr("设备通行证已失效，请重新扫码配对", "Device pass expired. Please scan a new pairing QR code."))
                    self.endCurrentSession(statusText: nil)
                } else {
                    self.showToast(msg)
                }

            case let .notice(msg):
                self.showToast(msg)

            case let .clipboard(text, _, _):
                if !text.isEmpty {
                    UIPasteboard.general.string = text
                }

            case let .cursor(shape):
                if let raw = Data(base64Encoded: shape.rgba),
                   let image = Self.makeRGBAImage(raw, width: Int(shape.w), height: Int(shape.h)) {
                    self.cursorImages[shape.id] = (
                        image: image,
                        hx: CGFloat(shape.hx),
                        hy: CGFloat(shape.hy),
                        scale: CGFloat(max(1, shape.scale))
                    )
                    self.onCursorUpdated?(self.cursorPos, self.cursorImages)
                }

            case .extended, .bitrate, .codec, .sharp, .unknown:
                break
            }
        }
    }

    nonisolated func webrtcDidReceiveDatagram(_ data: Data) {
        guard let kind = data.first else { return }
        if kind == WireConstants.kindAudio || kind == WireConstants.kindAudioOpus {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.lastDatagramTime = ProcessInfo.processInfo.systemUptime
                if self.audioEnabled {
                    self.audioPlayer.enqueueDatagram(data)
                }
            }
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.lastDatagramTime = ProcessInfo.processInfo.systemUptime
            if kind == WireConstants.kindPong, let pong = DatagramCodec.readPong(data) {
                let nowMs = ProcessInfo.processInfo.systemUptime * 1000.0
                self.clockSync.recordPong(clientMs: pong.clientMs, hostUs: pong.hostUs, nowMs: nowMs)
                self.rttMs = self.clockSync.rttMs
            } else if kind == WireConstants.kindCursor, let pos = DatagramCodec.readCursor(data) {
                self.cursorPos = pos
                self.onCursorUpdated?(pos, self.cursorImages)
            }
        }
    }

    nonisolated func webrtcDidReceiveVideoTrack(_ track: RTCVideoTrack, streamIndex: Int) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if streamIndex == 0 {
                track.isEnabled = true
                self.videoTrack = track
                self.onVideoTrackUpdated?(track)
            }
        }
    }

    nonisolated func webrtcDidDisconnect(reason: String) {
        Task { @MainActor [weak self] in
            self?.endCurrentSession(statusText: reason)
        }
    }

    private static func makeRGBAImage(_ rgba: Data, width: Int, height: Int) -> UIImage? {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)
        guard let provider = CGDataProvider(data: rgba as CFData),
              let cgImage = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: width * 4,
                  space: colorSpace,
                  bitmapInfo: bitmapInfo,
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
