import Foundation

public enum SignInCredential: Equatable, Sendable {
    case link(String)
    case token(String)
}

public struct ParsedPairing: Equatable, Sendable {
    public let relayURL: URL?
    public let hostKey: String?
    public let credential: SignInCredential?

    public init(relayURL: URL?, hostKey: String?, credential: SignInCredential?) {
        self.relayURL = relayURL
        self.hostKey = hostKey
        self.credential = credential
    }
}

/// Parses pairing QR codes, magic URLs, hash/query fragments, bare 32-hex link codes,
/// and host tokens. Mirrors `verra/web/auth-input.js` while also extracting `relayURL`
/// and `hostKey` (`?r=` or `#r=`) for native iPad pairing.
public enum PairingParser {
    public static func isHexLinkCode(_ text: String) -> Bool {
        guard text.count == 32 else { return false }
        return text.unicodeScalars.allSatisfy { s in
            (s.value >= 0x30 && s.value <= 0x39)
                || (s.value >= 0x41 && s.value <= 0x46)
                || (s.value >= 0x61 && s.value <= 0x66)
        }
    }

    /// Extracts only the credential (`link` or `token`), mirroring `parseSignInInput` in JS.
    public static func parseSignInInput(_ raw: String) -> SignInCredential? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://"),
           let url = URL(string: text) {
            if let fragment = url.fragment, let cred = extractCredential(fromParamString: fragment) {
                return cred
            }
            if let query = url.query, let cred = extractCredential(fromParamString: query) {
                return cred
            }
        }

        if text.contains("=") && (
            text.hasPrefix("#") || text.hasPrefix("?") || text.hasPrefix("l=") || text.hasPrefix("t=") || text.contains("&")
        ) {
            let cleaned = String(text.drop(while: { $0 == "#" || $0 == "?" }))
            if let cred = extractCredential(fromParamString: cleaned) {
                return cred
            }
        }

        return .token(text)
    }

    /// Parses a full pairing QR code or pasted URL into `(relayURL, hostKey, credential)`.
    public static func parsePairing(_ raw: String) -> ParsedPairing? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        var relayURL: URL?
        var hostKey: String?
        var credential: SignInCredential?

        if text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://"),
           let url = URL(string: text),
           let scheme = url.scheme,
           let host = url.host {
            var origin = URLComponents()
            origin.scheme = scheme
            origin.host = host
            origin.port = url.port
            relayURL = origin.url

            let queryParams = parseQueryItems(url.query ?? "")
            let hashParams = parseQueryItems(url.fragment ?? "")
            let candidateKey = (queryParams["r"] ?? hashParams["r"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let candidateKey, !candidateKey.isEmpty {
                hostKey = candidateKey
            }
            credential = extractCredential(from: hashParams) ?? extractCredential(from: queryParams)
            return ParsedPairing(relayURL: relayURL, hostKey: hostKey, credential: credential)
        }

        if text.contains("=") && (
            text.hasPrefix("#") || text.hasPrefix("?") || text.hasPrefix("r=") || text.hasPrefix("l=") || text.hasPrefix("t=") || text.contains("&")
        ) {
            let cleaned = String(text.drop(while: { $0 == "#" || $0 == "?" }))
            let params = parseQueryItems(cleaned)
            if let r = params["r"]?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty {
                hostKey = r
            }
            credential = extractCredential(from: params)
            if hostKey != nil || credential != nil {
                return ParsedPairing(relayURL: nil, hostKey: hostKey, credential: credential)
            }
        }

        if let cred = parseSignInInput(text) {
            return ParsedPairing(relayURL: nil, hostKey: nil, credential: cred)
        }
        return nil
    }

    private static func extractCredential(fromParamString raw: String) -> SignInCredential? {
        extractCredential(from: parseQueryItems(raw))
    }

    private static func extractCredential(from params: [String: String]) -> SignInCredential? {
        if let l = params["l"]?.trimmingCharacters(in: .whitespacesAndNewlines), isHexLinkCode(l) {
            return .link(l.lowercased())
        }
        if let t = params["t"]?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            return .token(t)
        }
        return nil
    }

    private static func parseQueryItems(_ raw: String) -> [String: String] {
        guard !raw.isEmpty else { return [:] }
        var components = URLComponents()
        components.percentEncodedQuery = raw
        var out: [String: String] = [:]
        for item in components.queryItems ?? [] {
            if let value = item.value, out[item.name] == nil {
                out[item.name] = value
            }
        }
        return out
    }
}
