import Foundation

public struct ICEServerConfig: Codable, Equatable, Sendable {
    public let urls: [String]
    public let username: String?
    public let credential: String?

    public init(urls: [String], username: String? = nil, credential: String? = nil) {
        self.urls = urls
        self.username = username
        self.credential = credential
    }

    private enum CodingKeys: String, CodingKey {
        case urls, username, credential
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let list = try? container.decode([String].self, forKey: .urls) {
            self.urls = list
        } else if let single = try? container.decode(String.self, forKey: .urls) {
            self.urls = [single]
        } else {
            self.urls = []
        }
        self.username = try container.decodeIfPresent(String.self, forKey: .username)
        self.credential = try container.decodeIfPresent(String.self, forKey: .credential)
    }
}

public struct SignalHello: Equatable, Sendable {
    public let online: Bool
    public let iceServers: [ICEServerConfig]
}

public struct SignalAnswer: Equatable, Sendable {
    public let sdp: String
    public let signature: String
}

public enum SignalingError: LocalizedError, Equatable, Sendable {
    case invalidRelayURL
    case invalidHostKey
    case hostOffline
    case unexpectedResponse(String)
    case remoteError(String)
    case signatureVerificationFailed
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .invalidRelayURL: return VerraL10n.tr("中继服务器地址无效", "Invalid relay URL")
        case .invalidHostKey: return VerraL10n.tr("Mac 主机公钥格式无效", "Invalid Mac host public key")
        case .hostOffline: return VerraL10n.tr("目标 Mac 当前离线，或未开启远程访问", "This Mac is offline or remote access is turned off")
        case let .unexpectedResponse(msg): return VerraL10n.tr("澄镜信令服务响应异常：\(msg)", "Unexpected Verra signaling response: \(msg)")
        case let .remoteError(msg): return msg
        case .signatureVerificationFailed: return VerraL10n.tr("无法验证目标 Mac 的身份签名，已中止连接", "Could not verify the Mac's identity signature; connection aborted")
        case .timedOut: return VerraL10n.tr("等待 Mac 响应超时", "Timed out waiting for the Mac to respond")
        }
    }
}

/// Handles HTTP online-status queries and WebSocket SDP offer/answer exchange with
/// the self-hosted Cloudflare Worker (`relay/src/worker.js` + `introducer.js`).
public final class SignalingClient: Sendable {
    public static let defaultSTUNURL = "stun:stun.cloudflare.com:3478"
    static let browserUserAgent = "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.waitsForConnectivity = false
            config.timeoutIntervalForRequest = 12
            config.timeoutIntervalForResource = 25
            self.session = URLSession(configuration: config)
        }
    }

    /// Queries `GET <relay>/signal/online?ids=<id1,id2,...>` for paired host cards.
    public func fetchOnlineStatus(relayURL: URL, hostIDs: [String]) async throws -> [String: Bool] {
        let validIDs = Array(Set(hostIDs.filter(HostIdentity.isValidHostID))).prefix(32)
        guard !validIDs.isEmpty else { return [:] }
        guard var components = URLComponents(url: relayURL, resolvingAgainstBaseURL: false) else {
            throw SignalingError.invalidRelayURL
        }
        components.path = "/signal/online"
        components.queryItems = [URLQueryItem(name: "ids", value: validIDs.joined(separator: ","))]
        guard let url = components.url else { throw SignalingError.invalidRelayURL }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.assumesHTTP3Capable = false
        request.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw SignalingError.unexpectedResponse(VerraL10n.tr("HTTP 状态异常", "Unexpected HTTP status"))
        }
        struct OnlineReply: Decodable {
            let online: [String: Bool]
        }
        return try JSONDecoder().decode(OnlineReply.self, from: data).online
    }

    /// Builds `wss://<relay>/signal/connect/<hostId>` (or `ws://` for local HTTP tests).
    public static func webSocketURL(relayURL: URL, hostID: String) throws -> URL {
        guard HostIdentity.isValidHostID(hostID),
              var components = URLComponents(url: relayURL, resolvingAgainstBaseURL: false) else {
            throw SignalingError.invalidRelayURL
        }
        switch components.scheme?.lowercased() {
        case "https", "wss": components.scheme = "wss"
        case "http", "ws": components.scheme = "ws"
        default: throw SignalingError.invalidRelayURL
        }
        components.path = "/signal/connect/\(hostID)"
        components.query = nil
        components.fragment = nil
        guard let url = components.url else { throw SignalingError.invalidRelayURL }
        return url
    }

    /// Opens a signaling WebSocket session for one connection attempt.
    public func openSession(relayURL: URL, hostKey: String) throws -> SignalingSession {
        guard let hostID = HostIdentity.hostID(fromPublicKey: hostKey) else {
            throw SignalingError.invalidHostKey
        }
        let wsURL = try Self.webSocketURL(relayURL: relayURL, hostID: hostID)
        var request = URLRequest(url: wsURL)
        request.timeoutInterval = 12
        request.assumesHTTP3Capable = false
        request.setValue(relayURL.absoluteString, forHTTPHeaderField: "Origin")
        request.setValue(Self.browserUserAgent, forHTTPHeaderField: "User-Agent")
        let task = session.webSocketTask(with: request)
        task.resume()
        return SignalingSession(task: task, hostKey: hostKey, relayURL: relayURL)
    }
}

public final class SignalingSession: @unchecked Sendable {
    private let task: URLSessionWebSocketTask
    private let hostKey: String
    private let relayURL: URL

    init(task: URLSessionWebSocketTask, hostKey: String, relayURL: URL) {
        self.task = task
        self.hostKey = hostKey
        self.relayURL = relayURL
    }

    public func receiveHello(timeoutSeconds: Double = 12.0) async throws -> SignalHello {
        let json = try await receiveJSON(timeoutSeconds: timeoutSeconds)
        guard json["t"] as? String == "hello" else {
            throw SignalingError.unexpectedResponse(VerraL10n.tr("未收到 hello", "Missing hello frame"))
        }
        let online = json["online"] as? Bool ?? false
        var servers: [ICEServerConfig] = []
        if let rawICE = json["iceServers"],
           let iceData = try? JSONSerialization.data(withJSONObject: rawICE),
           let decoded = try? JSONDecoder().decode([ICEServerConfig].self, from: iceData) {
            servers = decoded
        }
        let isLocal = ["localhost", "127.0.0.1"].contains(relayURL.host?.lowercased() ?? "")
        let merged = isLocal ? servers : [ICEServerConfig(urls: [SignalingClient.defaultSTUNURL])] + servers
        return SignalHello(online: online, iceServers: merged)
    }

    public func exchangeOffer(_ rawOfferSDP: String, timeoutSeconds: Double = 15.0) async throws -> SignalAnswer {
        let offerSDP = SDPBundler.bundledCandidates(rawOfferSDP)
        let payload = try JSONSerialization.data(withJSONObject: [
            "t": "offer",
            "sdp": offerSDP
        ])
        guard let text = String(data: payload, encoding: .utf8) else {
            throw SignalingError.unexpectedResponse(VerraL10n.tr("无法编码 offer", "Failed to encode offer"))
        }
        try await task.send(.string(text))

        let reply = try await receiveJSON(timeoutSeconds: timeoutSeconds)
        let type = reply["t"] as? String ?? ""
        if type == "error" {
            let msg = reply["msg"] as? String ?? VerraL10n.tr("主机拒绝了连接请求", "The Mac rejected the connection")
            throw SignalingError.remoteError(msg)
        }
        guard type == "answer",
              let answerSDP = reply["sdp"] as? String,
              let sig = reply["sig"] as? String else {
            throw SignalingError.unexpectedResponse(VerraL10n.tr("answer 字段不完整", "Incomplete answer payload"))
        }
        guard HostIdentity.verifyAnswer(
            hostKey: hostKey,
            offerSDP: offerSDP,
            answerSDP: answerSDP,
            signature: sig
        ) else {
            throw SignalingError.signatureVerificationFailed
        }
        return SignalAnswer(sdp: answerSDP, signature: sig)
    }

    public func close() {
        task.cancel(with: .normalClosure, reason: nil)
    }

    private func receiveJSON(timeoutSeconds: Double) async throws -> [String: Any] {
        let wsTask = self.task
        let data: Data = try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask {
                do {
                    let message = try await wsTask.receive()
                    switch message {
                    case let .string(text):
                        return Data(text.utf8)
                    case let .data(raw):
                        return raw
                    @unknown default:
                        throw SignalingError.unexpectedResponse(VerraL10n.tr("不支持的 WebSocket 帧类型", "Unsupported WebSocket frame"))
                    }
                } catch {
                    if let http = wsTask.response as? HTTPURLResponse {
                        throw SignalingError.unexpectedResponse("HTTP \(http.statusCode)")
                    }
                    throw error
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(1.0, timeoutSeconds) * 1_000_000_000))
                wsTask.cancel(with: .goingAway, reason: nil)
                throw SignalingError.timedOut
            }
            guard let first = try await group.next() else {
                throw SignalingError.timedOut
            }
            group.cancelAll()
            return first
        }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SignalingError.unexpectedResponse(VerraL10n.tr("JSON 格式非法", "Invalid JSON payload"))
        }
        return object
    }
}
