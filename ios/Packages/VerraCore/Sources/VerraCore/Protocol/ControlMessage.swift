import Foundation

public struct DisplayInfo: Codable, Equatable, Identifiable, Sendable {
    public let id: UInt32
    public let width: Int
    public let height: Int
    public let x: Double
    public let y: Double
    public let pointsWidth: Double
    public let pointsHeight: Double
    public let main: Bool
    public let builtin: Bool

    public init(
        id: UInt32,
        width: Int,
        height: Int,
        x: Double = 0,
        y: Double = 0,
        pointsWidth: Double,
        pointsHeight: Double,
        main: Bool = true,
        builtin: Bool = false
    ) {
        self.id = id
        self.width = width
        self.height = height
        self.x = x
        self.y = y
        self.pointsWidth = pointsWidth
        self.pointsHeight = pointsHeight
        self.main = main
        self.builtin = builtin
    }

    private enum CodingKeys: String, CodingKey {
        case id, width, height, x, y, main, builtin
        case pointsWidth = "points_width"
        case pointsHeight = "points_height"
    }
}

public struct HostPerms: Codable, Equatable, Sendable {
    public let input: Bool
    public let clipboard: Bool
    public let files: Bool
    public let owner: Bool

    public init(input: Bool, clipboard: Bool, files: Bool, owner: Bool) {
        self.input = input
        self.clipboard = clipboard
        self.files = files
        self.owner = owner
    }
}

public struct HostFeatures: Codable, Equatable, Sendable {
    public let hevc: Bool
    public let lossless: Bool
    public let nack: Bool
    public let extend: Bool
    public let extendAck: Bool
    public let fit: Bool
    public let cursor: Bool
    public let privacy: Bool

    public init(
        hevc: Bool = false,
        lossless: Bool = false,
        nack: Bool = false,
        extend: Bool = false,
        extendAck: Bool = false,
        fit: Bool = false,
        cursor: Bool = false,
        privacy: Bool = false
    ) {
        self.hevc = hevc
        self.lossless = lossless
        self.nack = nack
        self.extend = extend
        self.extendAck = extendAck
        self.fit = fit
        self.cursor = cursor
        self.privacy = privacy
    }

    private enum CodingKeys: String, CodingKey {
        case hevc, lossless, nack, extend, fit, cursor, privacy
        case extendAck = "extend_ack"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.hevc = try c.decodeIfPresent(Bool.self, forKey: .hevc) ?? false
        self.lossless = try c.decodeIfPresent(Bool.self, forKey: .lossless) ?? false
        self.nack = try c.decodeIfPresent(Bool.self, forKey: .nack) ?? false
        self.extend = try c.decodeIfPresent(Bool.self, forKey: .extend) ?? false
        self.extendAck = try c.decodeIfPresent(Bool.self, forKey: .extendAck) ?? false
        self.fit = try c.decodeIfPresent(Bool.self, forKey: .fit) ?? false
        self.cursor = try c.decodeIfPresent(Bool.self, forKey: .cursor) ?? false
        self.privacy = try c.decodeIfPresent(Bool.self, forKey: .privacy) ?? false
    }
}

public struct WelcomePayload: Codable, Equatable, Sendable {
    public let displays: [DisplayInfo]
    public let streams: [DisplayInfo]
    public let audio: Bool
    public let hostOS: String
    public let guest: Bool
    public let session: UInt64
    public let perms: HostPerms
    public let features: HostFeatures
    public let name: String?
    public let accent: String?
    public let computer: String
    public let codec: String

    private enum CodingKeys: String, CodingKey {
        case displays, streams, audio, guest, session, perms, features, name, accent, computer, codec
        case hostOS = "host_os"
    }
}

public struct CursorShapePayload: Codable, Equatable, Sendable {
    public let id: UInt32
    public let w: UInt32
    public let h: UInt32
    public let hx: UInt32
    public let hy: UInt32
    public let scale: Float
    public let rgba: String
}

/// Client-to-host control messages (`verra-host/src/control.rs::ClientMsg`).
public enum ClientControlMsg: Encodable, Equatable, Sendable {
    case hello(
        token: String? = nil,
        link: String? = nil,
        pass: String? = nil,
        device: String = "澄镜 iPad",
        codecs: [String] = ["h264", "opus", "nack"],
        ua: String = "VerraPad/1.0 (iPadOS)",
        cursor: Bool = true,
        acks: Bool = true
    )
    case localCursor(on: Bool)
    case selectDisplay(id: UInt32)
    case showAll
    case clipboard(text: String, html: String? = nil, paste: Bool = false)
    case clipboardImage(id: UInt32? = nil)
    case audio(on: Bool)
    case video(on: Bool)
    case viewport(streams: [[UInt32]?])
    case refresh(hz: Double)
    case fit(size: [UInt32]?)
    case extend(size: [UInt32]?, hidpi: Bool)
    case netStats(dropped: UInt32, frames: UInt32, latencyMs: Double?, receivedBps: UInt64)
    case sharp(on: Bool)
    case losslessReset

    private enum CodingKeys: String, CodingKey {
        case t, token, link, pass, device, codecs, ua, cursor, acks
        case on, id, text, html, paste, streams, hz, size, hidpi
        case dropped, frames
        case latencyMs = "latency_ms"
        case receivedBps = "received_bps"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .hello(token, link, pass, device, codecs, ua, cursor, acks):
            try c.encode("hello", forKey: .t)
            try c.encodeIfPresent(token, forKey: .token)
            try c.encodeIfPresent(link, forKey: .link)
            try c.encodeIfPresent(pass, forKey: .pass)
            try c.encode(device, forKey: .device)
            try c.encode(codecs, forKey: .codecs)
            try c.encode(ua, forKey: .ua)
            try c.encode(cursor, forKey: .cursor)
            try c.encode(acks, forKey: .acks)
        case let .localCursor(on):
            try c.encode("localCursor", forKey: .t)
            try c.encode(on, forKey: .on)
        case let .selectDisplay(id):
            try c.encode("selectDisplay", forKey: .t)
            try c.encode(id, forKey: .id)
        case .showAll:
            try c.encode("showAll", forKey: .t)
        case let .clipboard(text, html, paste):
            try c.encode("clipboard", forKey: .t)
            try c.encode(text, forKey: .text)
            try c.encodeIfPresent(html, forKey: .html)
            try c.encode(paste, forKey: .paste)
        case let .clipboardImage(id):
            try c.encode("clipboardImage", forKey: .t)
            try c.encodeIfPresent(id, forKey: .id)
        case let .audio(on):
            try c.encode("audio", forKey: .t)
            try c.encode(on, forKey: .on)
        case let .video(on):
            try c.encode("video", forKey: .t)
            try c.encode(on, forKey: .on)
        case let .viewport(streams):
            try c.encode("viewport", forKey: .t)
            try c.encode(streams, forKey: .streams)
        case let .refresh(hz):
            try c.encode("refresh", forKey: .t)
            try c.encode(hz, forKey: .hz)
        case let .fit(size):
            try c.encode("fit", forKey: .t)
            if let size {
                try c.encode(size, forKey: .size)
            } else {
                try c.encodeNil(forKey: .size)
            }
        case let .extend(size, hidpi):
            try c.encode("extend", forKey: .t)
            if let size {
                try c.encode(size, forKey: .size)
            } else {
                try c.encodeNil(forKey: .size)
            }
            try c.encode(hidpi, forKey: .hidpi)
        case let .netStats(dropped, frames, latencyMs, receivedBps):
            try c.encode("netStats", forKey: .t)
            try c.encode(dropped, forKey: .dropped)
            try c.encode(frames, forKey: .frames)
            try c.encode(latencyMs, forKey: .latencyMs)
            try c.encode(receivedBps, forKey: .receivedBps)
        case let .sharp(on):
            try c.encode("sharp", forKey: .t)
            try c.encode(on, forKey: .on)
        case .losslessReset:
            try c.encode("losslessReset", forKey: .t)
        }
    }
}

/// Host-to-client control messages (`verra-host/src/control.rs::ServerMsg`).
public enum ServerControlMsg: Decodable, Equatable, Sendable {
    case welcome(WelcomePayload)
    case waiting(msg: String)
    case denied(msg: String, ended: Bool)
    case extended(on: Bool)
    case notice(msg: String)
    case pass(pass: String, expires: UInt64, renewed: Bool)
    case layout(streams: [DisplayInfo], displays: [DisplayInfo]?)
    case bitrate(bps: UInt32)
    case clipboard(text: String, html: String?, image: Bool)
    case cursor(CursorShapePayload)
    case codec(codec: String)
    case sharp(mode: String)
    case error(msg: String)
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey {
        case t, msg, ended, on, pass, expires, renewed, streams, displays, bps
        case text, html, image, codec, mode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .t)
        switch type {
        case "welcome":
            self = .welcome(try WelcomePayload(from: decoder))
        case "waiting":
            self = .waiting(msg: try c.decode(String.self, forKey: .msg))
        case "denied":
            self = .denied(
                msg: try c.decode(String.self, forKey: .msg),
                ended: try c.decodeIfPresent(Bool.self, forKey: .ended) ?? false
            )
        case "extended":
            self = .extended(on: try c.decode(Bool.self, forKey: .on))
        case "notice":
            self = .notice(msg: try c.decode(String.self, forKey: .msg))
        case "pass":
            self = .pass(
                pass: try c.decode(String.self, forKey: .pass),
                expires: try c.decode(UInt64.self, forKey: .expires),
                renewed: try c.decodeIfPresent(Bool.self, forKey: .renewed) ?? false
            )
        case "layout":
            self = .layout(
                streams: try c.decode([DisplayInfo].self, forKey: .streams),
                displays: try c.decodeIfPresent([DisplayInfo].self, forKey: .displays)
            )
        case "bitrate":
            self = .bitrate(bps: try c.decode(UInt32.self, forKey: .bps))
        case "clipboard":
            self = .clipboard(
                text: try c.decode(String.self, forKey: .text),
                html: try c.decodeIfPresent(String.self, forKey: .html),
                image: try c.decodeIfPresent(Bool.self, forKey: .image) ?? false
            )
        case "cursor":
            self = .cursor(try CursorShapePayload(from: decoder))
        case "codec":
            self = .codec(codec: try c.decode(String.self, forKey: .codec))
        case "sharp":
            self = .sharp(mode: try c.decode(String.self, forKey: .mode))
        case "error":
            self = .error(msg: try c.decode(String.self, forKey: .msg))
        default:
            self = .unknown(type: type)
        }
    }
}
