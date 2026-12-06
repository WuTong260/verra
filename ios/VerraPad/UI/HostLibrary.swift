import Foundation
import VerraCore

/// Manages saved paired Macs in Keychain and polls their live online status via the
/// self-hosted Cloudflare Worker `/signal/online` endpoint.
@MainActor
@Observable
final class HostLibrary {
    private let store: any HostStore
    private let signaling = SignalingClient()

    private(set) var hosts: [PairedHost] = []
    private(set) var onlineStatus: [String: Bool] = [:]
    private(set) var isRefreshing = false

    init(store: any HostStore) {
        self.store = store
        self.hosts = (try? store.loadHosts()) ?? []
    }

    func upsert(_ host: PairedHost) {
        if let idx = hosts.firstIndex(where: { $0.id == host.id }) {
            hosts[idx] = host
        } else {
            hosts.insert(host, at: 0)
        }
        persist()
    }

    func remove(id: String) {
        hosts.removeAll { $0.id == id }
        onlineStatus.removeValue(forKey: id)
        persist()
    }

    func refreshOnlineStatus() async {
        guard !hosts.isEmpty else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let grouped = Dictionary(grouping: hosts, by: \.relayURL)
        var merged: [String: Bool] = [:]
        for (relayURL, groupHosts) in grouped {
            let ids = groupHosts.map(\.id)
            if let result = try? await signaling.fetchOnlineStatus(relayURL: relayURL, hostIDs: ids) {
                for (id, online) in result {
                    merged[id] = online
                }
            }
        }
        onlineStatus = merged
    }

    /// Parses a scanned QR code or pasted pairing link and returns `(host, oneTimeLinkCode)`.
    func parseAndPrepareHost(from rawInput: String, defaultRelayURL: URL? = nil) throws -> (PairedHost, String?) {
        guard let parsed = PairingParser.parsePairing(rawInput) else {
            throw SignalingError.unexpectedResponse(VerraL10n.tr("未识别到有效的澄镜配对二维码或链接", "Unrecognized Verra pairing QR code or link"))
        }
        guard let hostKey = parsed.hostKey, HostIdentity.isValidHostKey(hostKey),
              let hostID = HostIdentity.hostID(fromPublicKey: hostKey) else {
            throw SignalingError.invalidHostKey
        }
        guard let relayURL = parsed.relayURL ?? defaultRelayURL else {
            throw SignalingError.invalidRelayURL
        }

        let linkCode: String?
        switch parsed.credential {
        case let .link(code): linkCode = code
        case let .token(raw) where PairingParser.isHexLinkCode(raw): linkCode = raw.lowercased()
        default: linkCode = nil
        }

        if let existing = hosts.first(where: { $0.id == hostID }) {
            var updated = existing
            updated.relayURL = relayURL
            upsert(updated)
            return (updated, linkCode)
        }

        let newHost = PairedHost(
            id: hostID,
            name: "Mac (\(hostID.prefix(6)))",
            relayURL: relayURL,
            hostKey: hostKey,
            pass: nil,
            preferredDisplayMode: .fit,
            preferredTouchMode: .direct
        )
        upsert(newHost)
        return (newHost, linkCode)
    }

    private func persist() {
        try? store.saveHosts(hosts)
    }
}
