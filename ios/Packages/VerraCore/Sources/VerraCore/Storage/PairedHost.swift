import Foundation

/// A paired Mac host saved on the iPad. Pass credentials are redacted from debug descriptions.
public struct PairedHost: Identifiable, Codable, Equatable, Sendable, CustomDebugStringConvertible {
    public let id: String               // 22-char hostID derived from hostKey
    public var name: String             // Human-readable name (e.g. "Mac mini")
    public var relayURL: URL            // e.g. https://verra.example.workers.dev
    public var hostKey: String          // 87-char base64url P-256 public key
    public var pass: String?            // Owner pass redeemed from one-time link
    public var passExpires: UInt64?     // Unix seconds
    public var lastConnectedAt: Date?
    public var preferredDisplayMode: DisplayMode
    public var preferredTouchMode: TouchMode

    public init(
        id: String,
        name: String,
        relayURL: URL,
        hostKey: String,
        pass: String? = nil,
        passExpires: UInt64? = nil,
        lastConnectedAt: Date? = nil,
        preferredDisplayMode: DisplayMode = .fit,
        preferredTouchMode: TouchMode = .direct
    ) {
        self.id = id
        self.name = name
        self.relayURL = relayURL
        self.hostKey = hostKey
        self.pass = pass
        self.passExpires = passExpires
        self.lastConnectedAt = lastConnectedAt
        self.preferredDisplayMode = preferredDisplayMode
        self.preferredTouchMode = preferredTouchMode
    }

    public var debugDescription: String {
        "PairedHost(id: \(id), name: \(name), relay: \(relayURL.host ?? "?"), hasPass: \(pass != nil))"
    }
}
