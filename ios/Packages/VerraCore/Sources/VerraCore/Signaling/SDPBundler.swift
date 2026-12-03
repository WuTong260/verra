import Foundation

/// Compacts WebRTC offer SDPs so ICE candidates appear only on the first m-line of a
/// single BUNDLE group, mirroring `verra/web/rtc.js::bundledCandidates`.
public enum SDPBundler {
    public static func bundledCandidates(_ sdp: String) -> String {
        let lines = sdp.components(separatedBy: "\r\n")
        let groupLine = lines.first(where: { $0.hasPrefix("a=group:BUNDLE ") })
        let group = groupLine?
            .dropFirst("a=group:BUNDLE ".count)
            .split(separator: " ")
            .map(String.init) ?? []

        var sections: [[String]] = []
        for line in lines {
            if line.hasPrefix("m=") || sections.isEmpty {
                sections.append([])
            }
            sections[sections.count - 1].append(line)
        }

        let media = Array(sections.dropFirst())
        guard !media.isEmpty, let firstMid = group.first else {
            return sdp
        }

        func mid(of section: [String]) -> String? {
            section.first(where: { $0.hasPrefix("a=mid:") }).map { String($0.dropFirst(6)) }
        }

        let allBundled = media.allSatisfy { sec in
            guard let m = mid(of: sec) else { return false }
            return group.contains(m)
        }
        guard allBundled else { return sdp }

        func isCandidate(_ line: String) -> Bool {
            line.hasPrefix("a=candidate:") || line == "a=end-of-candidates"
        }

        var result: [String] = sections[0]
        for sec in media {
            if mid(of: sec) == firstMid {
                result.append(contentsOf: sec)
            } else {
                result.append(contentsOf: sec.filter { !isCandidate($0) })
            }
        }
        return result.joined(separator: "\r\n")
    }
}

/// Tracks RTT and estimates host clock offset using the lowest-RTT recent sample,
/// mirroring `verra/web/worker.js::onPong`.
public struct ClockSync: Sendable {
    private struct Sample: Sendable {
        let rttMs: Double
        let offsetUs: Double
    }

    private let maxSamples: Int
    private var samples: [Sample] = []
    public private(set) var rttMs: Double = 0
    public private(set) var clockOffsetUs: Double = 0
    public private(set) var isSynced: Bool = false

    public init(maxSamples: Int = 16) {
        self.maxSamples = max(1, maxSamples)
    }

    public mutating func recordPong(clientMs: Double, hostUs: UInt64, nowMs: Double) {
        let rtt = max(0, nowMs - clientMs)
        let offset = Double(hostUs) - ((clientMs + nowMs) / 2.0) * 1000.0
        samples.append(Sample(rttMs: rtt, offsetUs: offset))
        if samples.count > maxSamples {
            samples.removeFirst()
        }
        if let best = samples.min(by: { $0.rttMs < $1.rttMs }) {
            clockOffsetUs = best.offsetUs
            isSynced = true
        }
        rttMs = rtt
    }

    public func hostNowUs(nowMs: Double) -> Double? {
        guard isSynced else { return nil }
        return nowMs * 1000.0 + clockOffsetUs
    }

    public mutating func reset() {
        samples.removeAll(keepingCapacity: false)
        rttMs = 0
        clockOffsetUs = 0
        isSynced = false
    }
}
