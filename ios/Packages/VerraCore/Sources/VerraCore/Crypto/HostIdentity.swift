import CryptoKit
import Foundation

/// Host identity derivation and answer verification matching `verra-host/src/remote.rs`
/// and `relay/src/introducer.js`.
public enum HostIdentity {
    /// Expected length of an uncompressed P-256 public key (0x04 || X || Y).
    public static let rawPublicKeyLength = 65
    /// Expected length of a base64url-encoded 65-byte key without padding.
    public static let encodedPublicKeyLength = 87
    /// Expected length of a base64url-encoded 16-byte host ID without padding.
    public static let encodedHostIDLength = 22

    /// Returns true if `key` is a valid 87-char base64url-encoded uncompressed P-256 point.
    public static func isValidHostKey(_ key: String) -> Bool {
        guard key.count == encodedPublicKeyLength,
              let raw = Base64URL.decode(key),
              raw.count == rawPublicKeyLength else {
            return false
        }
        return (try? P256.Signing.PublicKey(x963Representation: raw)) != nil
    }

    /// Returns true if `id` is a valid 22-char base64url host ID.
    public static func isValidHostID(_ id: String) -> Bool {
        guard id.count == encodedHostIDLength else { return false }
        return id.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39)
                || (scalar.value >= 0x41 && scalar.value <= 0x5A)
                || (scalar.value >= 0x61 && scalar.value <= 0x7A)
                || scalar == "-" || scalar == "_"
        }
    }

    /// Derives the introducer host ID: base64url(SHA-256(rawPublicKey)[0..<16]).
    public static func hostID(fromPublicKey hostKey: String) -> String? {
        guard let raw = Base64URL.decode(hostKey), raw.count == rawPublicKeyLength else {
            return nil
        }
        let digest = SHA256.hash(data: raw)
        return Base64URL.encode(Data(digest.prefix(16)))
    }

    /// Exact payload signed by the Verra host for a WebRTC answer (`remote.rs::signed_payload`).
    public static func signedAnswerPayload(offerSDP: String, answerSDP: String) -> Data {
        Data("glass-rtc-v1\n\(offerSDP)\n--\n\(answerSDP)".utf8)
    }

    /// Verifies the host's ECDSA P-256 SHA-256 (IEEE P1363 raw 64-byte) signature over the
    /// offer + answer SDPs so an untrusted signaling relay cannot MITM the DTLS fingerprint.
    public static func verifyAnswer(
        hostKey: String,
        offerSDP: String,
        answerSDP: String,
        signature: String
    ) -> Bool {
        guard let rawKey = Base64URL.decode(hostKey),
              let rawSig = Base64URL.decode(signature),
              rawKey.count == rawPublicKeyLength,
              rawSig.count == 64,
              let publicKey = try? P256.Signing.PublicKey(x963Representation: rawKey),
              let ecdsaSignature = try? P256.Signing.ECDSASignature(rawRepresentation: rawSig) else {
            return false
        }
        let payload = signedAnswerPayload(offerSDP: offerSDP, answerSDP: answerSDP)
        return publicKey.isValidSignature(ecdsaSignature, for: payload)
    }
}
