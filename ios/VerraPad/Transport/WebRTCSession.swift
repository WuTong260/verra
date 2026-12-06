import Foundation
import VerraCore
@preconcurrency import WebRTC

struct WebRTCStatsSnapshot: Sendable {
    let fps: Double
    let mbps: Double
    let dropped: UInt64
    let rttMs: Double?
    let usingRelay: Bool?
}

protocol WebRTCSessionDelegate: AnyObject, Sendable {
    func webrtcDidUpdateStage(_ text: String)
    func webrtcDidOpen()
    func webrtcDidReceiveControl(_ message: ServerControlMsg)
    func webrtcDidReceiveDatagram(_ data: Data)
    func webrtcDidReceiveVideoTrack(_ track: RTCVideoTrack, streamIndex: Int)
    func webrtcDidDisconnect(reason: String)
}

/// Manages a single WebRTC PeerConnection to a Verra Mac host:
/// - Signaling over the self-hosted Cloudflare Worker with P-256 ECDSA answer verification
/// - 4 `recvonly` H.264 RTP video transceivers (High profile + RTX preferred)
/// - DataChannel `"d"` (unordered, 0 retransmits) for `verra-proto` datagrams
/// - DataChannel `"bi"` (ordered) for `[u32 LE][JSON]` control frames
/// - DataChannel `"uni"` (ordered) prefixed with `0x49 ('I')` for 12-byte `InputEvent` stream
final class WebRTCSession: NSObject, @unchecked Sendable {
    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        let encoderFactory = RTCDefaultVideoEncoderFactory()
        let decoderFactory = RTCDefaultVideoDecoderFactory()
        return RTCPeerConnectionFactory(encoderFactory: encoderFactory, decoderFactory: decoderFactory)
    }()

    private let queue = DispatchQueue(label: "com.verra.ipad.webrtc")
    private let signaling = SignalingClient()
    private let relayURL: URL
    private let hostKey: String

    weak var delegate: WebRTCSessionDelegate?

    private var signalingSession: SignalingSession?
    private var peerConnection: RTCPeerConnection?
    private var dgramChannel: RTCDataChannel?
    private var controlChannel: RTCDataChannel?
    private var inputChannel: RTCDataChannel?
    private var videoTransceivers: [RTCRtpTransceiver] = []
    private var controlFramer = ControlFramer()

    private var iceGatherContinuation: CheckedContinuation<Void, Never>?
    private var dataChannelOpenContinuation: CheckedContinuation<Void, Error>?
    private var controlOutboundQueue: [Data] = []
    private var inputOutboundQueue: [Data] = []
    private var inputHeaderSent = false
    private var hasTurnServer = false
    private var isClosed = false

    // Rolling stats baseline for delta FPS / Mbps calculation
    private var lastFramesDecoded: UInt64 = 0
    private var lastBytesReceived: UInt64 = 0
    private var lastFramesDropped: UInt64 = 0
    private var lastStatsTime: TimeInterval = 0

    init(relayURL: URL, hostKey: String) {
        self.relayURL = relayURL
        self.hostKey = hostKey
        super.init()
    }

    func connect() async throws {
        delegate?.webrtcDidUpdateStage(VerraL10n.tr("1/5 正在连接信令中继…", "1/5 Connecting to signaling relay…"))
        let sig = try signaling.openSession(relayURL: relayURL, hostKey: hostKey)
        self.signalingSession = sig

        let hello = try await sig.receiveHello(timeoutSeconds: 12.0)
        guard hello.online else {
            sig.close()
            throw SignalingError.hostOffline
        }
        self.hasTurnServer = hello.hasTurnServer

        delegate?.webrtcDidUpdateStage(VerraL10n.tr("2/5 正在初始化视频通道…", "2/5 Initializing video pipeline…"))
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.bundlePolicy = .maxBundle
        config.rtcpMuxPolicy = .require
        config.continualGatheringPolicy = .gatherOnce
        config.iceServers = hello.iceServers.map { server in
            if let user = server.username, let cred = server.credential {
                return RTCIceServer(urlStrings: server.urls, username: user, credential: cred)
            }
            return RTCIceServer(urlStrings: server.urls)
        }

        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let pc = Self.factory.peerConnection(with: config, constraints: constraints, delegate: self) else {
            sig.close()
            throw SignalingError.unexpectedResponse(VerraL10n.tr("无法初始化 RTCPeerConnection", "Failed to initialize RTCPeerConnection"))
        }
        self.peerConnection = pc

        // 1. Unreliable datagram channel "d" (ordered: false, maxRetransmits: 0)
        let dgramConfig = RTCDataChannelConfiguration()
        dgramConfig.isOrdered = false
        dgramConfig.maxRetransmits = 0
        guard let dgram = pc.dataChannel(forLabel: "d", configuration: dgramConfig) else {
            throw SignalingError.unexpectedResponse(VerraL10n.tr("无法创建数据报通道", "Failed to create datagram channel"))
        }
        dgram.delegate = self
        self.dgramChannel = dgram

        // 2. Four recvonly H.264 RTP video transceivers matching verra-host/src/rtp.rs
        let preferredCodecs = Self.preferredH264Codecs()
        var transceivers: [RTCRtpTransceiver] = []
        for _ in 0..<WireConstants.maxStreams {
            let initParams = RTCRtpTransceiverInit()
            initParams.direction = .recvOnly
            if let transceiver = pc.addTransceiver(of: .video, init: initParams) {
                if !preferredCodecs.isEmpty {
                    transceiver.setCodecPreferences(preferredCodecs)
                }
                transceivers.append(transceiver)
            }
        }
        self.videoTransceivers = transceivers

        // 3. Create offer and wait up to 3s for ICE gathering
        delegate?.webrtcDidUpdateStage(VerraL10n.tr("3/5 正在收集网络候选地址…", "3/5 Gathering network candidates…"))
        let offer = try await createOffer(pc: pc)
        try await setLocalDescription(pc: pc, sdp: offer)
        await waitForICEGathering(pc: pc, timeoutSeconds: 3.0)

        guard let gatheredOffer = pc.localDescription?.sdp else {
            throw SignalingError.unexpectedResponse(VerraL10n.tr("本地 Offer SDP 为空", "Local offer SDP is empty"))
        }

        // 4. Exchange offer -> signed answer & verify host P-256 ECDSA signature
        delegate?.webrtcDidUpdateStage(VerraL10n.tr("4/5 正在向 Mac 发送连接请求…", "4/5 Sending connection request to Mac…"))
        let answer = try await sig.exchangeOffer(gatheredOffer, timeoutSeconds: 15.0)
        sig.close()
        self.signalingSession = nil

        let remoteDesc = RTCSessionDescription(type: .answer, sdp: answer.sdp)
        try await setRemoteDescription(pc: pc, sdp: remoteDesc)

        // Bind stream 0 video track immediately after setRemoteDescription (Unified Plan)
        if let firstTrack = videoTransceivers.first?.receiver.track as? RTCVideoTrack {
            firstTrack.isEnabled = true
            delegate?.webrtcDidReceiveVideoTrack(firstTrack, streamIndex: 0)
        }

        // 5. Wait for DataChannel "d" to open (ICE + DTLS ready)
        delegate?.webrtcDidUpdateStage(VerraL10n.tr("5/5 正在建立端到端加密通道…", "5/5 Establishing encrypted peer-to-peer link…"))
        try await waitForDataChannelOpen(timeoutSeconds: 20.0)

        // 6. Open reliable control ("bi") and input ("uni") channels
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            queue.async { [weak self] in
                guard let self else { cont.resume(); return }
                let biConfig = RTCDataChannelConfiguration()
                biConfig.isOrdered = true
                if let bi = pc.dataChannel(forLabel: "bi", configuration: biConfig) {
                    bi.delegate = self
                    self.controlChannel = bi
                }

                let uniConfig = RTCDataChannelConfiguration()
                uniConfig.isOrdered = true
                if let uni = pc.dataChannel(forLabel: "uni", configuration: uniConfig) {
                    uni.delegate = self
                    self.inputChannel = uni
                }
                cont.resume()
            }
        }

        delegate?.webrtcDidOpen()
    }

    func sendControl(_ msg: ClientControlMsg) {
        guard let framed = try? ControlFramer.encode(msg) else { return }
        queue.async { [weak self] in
            guard let self, !self.isClosed else { return }
            self.controlOutboundQueue.append(framed)
            self.flushControlQueue()
        }
    }

    func sendInput(_ event: InputEvent) {
        sendInputs([event])
    }

    func sendInputs(_ events: [InputEvent]) {
        guard !events.isEmpty else { return }
        var batch = Data(capacity: events.count * WireConstants.inputEventLen)
        for ev in events {
            batch.append(ev.encode())
        }
        queue.async { [weak self] in
            guard let self, !self.isClosed else { return }
            self.inputOutboundQueue.append(batch)
            self.flushInputQueue()
        }
    }

    func sendDatagram(_ data: Data) {
        queue.async { [weak self] in
            guard let self, !self.isClosed, let ch = self.dgramChannel,
                  ch.readyState == .open, ch.bufferedAmount < 256 * 1024 else {
                return
            }
            ch.sendData(RTCDataBuffer(data: data, isBinary: true))
        }
    }

    func fetchStats() async -> WebRTCStatsSnapshot? {
        guard let pc = peerConnection else { return nil }
        return await withCheckedContinuation { cont in
            pc.statistics { [weak self] report in
                guard let self else {
                    cont.resume(returning: nil)
                    return
                }
                var frames: UInt64 = 0
                var bytes: UInt64 = 0
                var dropped: UInt64 = 0
                var rttMs: Double?
                var usingRelay: Bool?
                var candidateTypes: [String: String] = [:]

                for (_, stat) in report.statistics {
                    if stat.type == "local-candidate" || stat.type == "remote-candidate" {
                        if let t = stat.values["candidateType"] as? String {
                            candidateTypes[stat.id] = t
                        }
                    }
                }
                for (_, stat) in report.statistics {
                    if stat.type == "inbound-rtp", (stat.values["kind"] as? String) == "video" {
                        frames += (stat.values["framesDecoded"] as? NSNumber)?.uint64Value ?? 0
                        bytes += (stat.values["bytesReceived"] as? NSNumber)?.uint64Value ?? 0
                        dropped += (stat.values["framesDropped"] as? NSNumber)?.uint64Value ?? 0
                    } else if stat.type == "candidate-pair",
                              (stat.values["nominated"] as? NSNumber)?.boolValue == true,
                              (stat.values["state"] as? String) == "succeeded" {
                        if let rttSec = (stat.values["currentRoundTripTime"] as? NSNumber)?.doubleValue {
                            rttMs = rttSec * 1000.0
                        }
                        let localType = (stat.values["localCandidateId"] as? String).flatMap { candidateTypes[$0] }
                        let remoteType = (stat.values["remoteCandidateId"] as? String).flatMap { candidateTypes[$0] }
                        usingRelay = (localType == "relay" || remoteType == "relay")
                    }
                }

                let now = Date.timeIntervalSinceReferenceDate
                let dt = max(0.25, now - self.lastStatsTime)
                let snap: WebRTCStatsSnapshot
                if self.lastStatsTime == 0 || frames < self.lastFramesDecoded || bytes < self.lastBytesReceived {
                    snap = WebRTCStatsSnapshot(fps: 0, mbps: 0, dropped: 0, rttMs: rttMs, usingRelay: usingRelay)
                } else {
                    let df = Double(frames - self.lastFramesDecoded) / dt
                    let dbps = Double(bytes - self.lastBytesReceived) * 8.0 / dt / 1_000_000.0
                    let ddrop = dropped - self.lastFramesDropped
                    snap = WebRTCStatsSnapshot(fps: df, mbps: dbps, dropped: ddrop, rttMs: rttMs, usingRelay: usingRelay)
                }
                self.lastFramesDecoded = frames
                self.lastBytesReceived = bytes
                self.lastFramesDropped = dropped
                self.lastStatsTime = now
                cont.resume(returning: snap)
            }
        }
    }

    func close() {
        queue.async { [weak self] in
            guard let self, !self.isClosed else { return }
            self.isClosed = true
            self.signalingSession?.close()
            self.signalingSession = nil
            if let cont = self.iceGatherContinuation {
                self.iceGatherContinuation = nil
                cont.resume()
            }
            if let cont = self.dataChannelOpenContinuation {
                self.dataChannelOpenContinuation = nil
                cont.resume(throwing: SignalingError.remoteError(VerraL10n.tr("连接已关闭", "Connection closed")))
            }
            for ch in [self.controlChannel, self.inputChannel] {
                if let ch, ch.readyState == .open {
                    ch.sendData(RTCDataBuffer(data: Data("end".utf8), isBinary: false))
                }
                ch?.close()
            }
            self.dgramChannel?.close()
            self.peerConnection?.close()
            self.peerConnection = nil
            self.dgramChannel = nil
            self.controlChannel = nil
            self.inputChannel = nil
            self.videoTransceivers.removeAll()
        }
    }

    private func flushControlQueue() {
        guard let ch = controlChannel, ch.readyState == .open else { return }
        let chunkLimit = 16 * 1024
        while !controlOutboundQueue.isEmpty && ch.bufferedAmount < 1024 * 1024 {
            let item = controlOutboundQueue.removeFirst()
            var offset = 0
            while offset < item.count {
                let end = min(offset + chunkLimit, item.count)
                let slice = item.subdata(in: offset..<end)
                ch.sendData(RTCDataBuffer(data: slice, isBinary: true))
                offset = end
            }
        }
    }

    private func flushInputQueue() {
        guard let ch = inputChannel, ch.readyState == .open else { return }
        if !inputHeaderSent {
            inputHeaderSent = true
            ch.sendData(RTCDataBuffer(data: Data([WireConstants.streamInput]), isBinary: true))
        }
        while !inputOutboundQueue.isEmpty && ch.bufferedAmount < 512 * 1024 {
            let batch = inputOutboundQueue.removeFirst()
            ch.sendData(RTCDataBuffer(data: batch, isBinary: true))
        }
    }

    private static func preferredH264Codecs() -> [RTCRtpCodecCapability] {
        let caps = factory.rtpReceiverCapabilities(forKind: kRTCMediaStreamTrackKindVideo).codecs
        let rankOrder = ["6400", "640c", "4d00", "42e0", "4200"]
        func profileRank(_ codec: RTCRtpCodecCapability) -> Int {
            let fmtp = codec.parameters["profile-level-id"] ?? ""
            let prefix = String(fmtp.prefix(4)).lowercased()
            return rankOrder.firstIndex(of: prefix) ?? rankOrder.count
        }
        let h264 = caps.filter { codec in
            codec.name.caseInsensitiveCompare("H264") == .orderedSame
                && codec.parameters["packetization-mode"] == "1"
        }.sorted { a, b in
            profileRank(a) < profileRank(b)
        }
        let rtx = caps.filter { codec in
            codec.name.caseInsensitiveCompare("rtx") == .orderedSame
        }
        return h264 + rtx
    }

    private func createOffer(pc: RTCPeerConnection) async throws -> RTCSessionDescription {
        try await withCheckedThrowingContinuation { cont in
            let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
            pc.offer(for: constraints) { sdp, error in
                if let error { cont.resume(throwing: error) }
                else if let sdp { cont.resume(returning: sdp) }
                else { cont.resume(throwing: SignalingError.unexpectedResponse(VerraL10n.tr("createOffer 返回空", "createOffer returned empty SDP"))) }
            }
        }
    }

    private func setLocalDescription(pc: RTCPeerConnection, sdp: RTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pc.setLocalDescription(sdp) { error in
                if let error { cont.resume(throwing: error) }
                else { cont.resume() }
            }
        }
    }

    private func setRemoteDescription(pc: RTCPeerConnection, sdp: RTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pc.setRemoteDescription(sdp) { error in
                if let error { cont.resume(throwing: error) }
                else { cont.resume() }
            }
        }
    }

    private func waitForICEGathering(pc: RTCPeerConnection, timeoutSeconds: Double) async {
        if pc.iceGatheringState == .complete { return }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            queue.async { [weak self] in
                guard let self else { cont.resume(); return }
                if pc.iceGatheringState == .complete || self.isClosed {
                    cont.resume()
                    return
                }
                self.iceGatherContinuation = cont
                self.queue.asyncAfter(deadline: .now() + timeoutSeconds) { [weak self] in
                    guard let self, let pending = self.iceGatherContinuation else { return }
                    self.iceGatherContinuation = nil
                    pending.resume()
                }
            }
        }
    }

    private func waitForDataChannelOpen(timeoutSeconds: Double) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async { [weak self] in
                guard let self else {
                    cont.resume(throwing: SignalingError.remoteError(VerraL10n.tr("会话已释放", "Session released")))
                    return
                }
                if self.dgramChannel?.readyState == .open {
                    cont.resume()
                    return
                }
                self.dataChannelOpenContinuation = cont
                self.queue.asyncAfter(deadline: .now() + timeoutSeconds) { [weak self] in
                    guard let self, let pending = self.dataChannelOpenContinuation else { return }
                    self.dataChannelOpenContinuation = nil
                    let err: SignalingError = self.hasTurnServer ? .turnConnectionUnstable : .p2pBlockedWithoutTurn
                    pending.resume(throwing: err)
                }
            }
        }
    }
}

extension WebRTCSession: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {
        if newState == .complete {
            queue.async { [weak self] in
                guard let self, let cont = self.iceGatherContinuation else { return }
                self.iceGatherContinuation = nil
                cont.resume()
            }
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCPeerConnectionState) {
        if newState == .failed || newState == .closed {
            queue.async { [weak self] in
                guard let self else { return }
                if let cont = self.dataChannelOpenContinuation {
                    self.dataChannelOpenContinuation = nil
                    let err: SignalingError = self.hasTurnServer ? .turnConnectionUnstable : .p2pBlockedWithoutTurn
                    cont.resume(throwing: err)
                }
                if !self.isClosed {
                    self.isClosed = true
                    self.delegate?.webrtcDidDisconnect(reason: newState == .failed ? VerraL10n.tr("连接中断", "Connection lost") : VerraL10n.tr("连接已关闭", "Connection closed"))
                }
            }
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams mediaStreams: [RTCMediaStream]) {
        guard let track = rtpReceiver.track as? RTCVideoTrack else { return }
        let idx = videoTransceivers.firstIndex(where: { $0.receiver === rtpReceiver }) ?? 0
        if idx == 0 {
            track.isEnabled = true
            delegate?.webrtcDidReceiveVideoTrack(track, streamIndex: 0)
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didStartReceivingOn transceiver: RTCRtpTransceiver) {
        guard let track = transceiver.receiver.track as? RTCVideoTrack else { return }
        let idx = videoTransceivers.firstIndex(where: { $0 === transceiver }) ?? 0
        if idx == 0 {
            track.isEnabled = true
            delegate?.webrtcDidReceiveVideoTrack(track, streamIndex: 0)
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
        // Incoming host-initiated unidirectional channels (clipboard image / lossless / files)
        dataChannel.delegate = self
    }
}

extension WebRTCSession: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        queue.async { [weak self] in
            guard let self else { return }
            if dataChannel === self.dgramChannel {
                if dataChannel.readyState == .open, let cont = self.dataChannelOpenContinuation {
                    self.dataChannelOpenContinuation = nil
                    cont.resume()
                } else if dataChannel.readyState == .closed, !self.isClosed {
                    self.isClosed = true
                    self.delegate?.webrtcDidDisconnect(reason: VerraL10n.tr("数据通道已断开", "Data channel closed"))
                }
            } else if dataChannel === self.controlChannel, dataChannel.readyState == .open {
                self.flushControlQueue()
            } else if dataChannel === self.inputChannel, dataChannel.readyState == .open {
                self.flushInputQueue()
            }
        }
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        if dataChannel === dgramChannel {
            if buffer.isBinary {
                delegate?.webrtcDidReceiveDatagram(buffer.data)
            }
            return
        }
        if dataChannel === controlChannel {
            if !buffer.isBinary {
                if String(data: buffer.data, encoding: .utf8) == "end", !isClosed {
                    delegate?.webrtcDidDisconnect(reason: VerraL10n.tr("控制通道已关闭", "Control channel closed"))
                }
                return
            }
            queue.async { [weak self] in
                guard let self else { return }
                do {
                    let payloads = try self.controlFramer.append(buffer.data)
                    let decoder = JSONDecoder()
                    for payload in payloads {
                        if let msg = try? decoder.decode(ServerControlMsg.self, from: payload) {
                            self.delegate?.webrtcDidReceiveControl(msg)
                        }
                    }
                } catch {
                    self.delegate?.webrtcDidDisconnect(reason: VerraL10n.tr("控制流帧解析失败", "Control stream framing error"))
                }
            }
        }
    }
}
