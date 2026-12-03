import Foundation
import XCTest
@testable import VerraCore

final class SDPBundlerAndGeometryTests: XCTestCase {
    func testBundledCandidatesKeepsOnlyFirstBundledMLine() {
        func makeOffer(bundle: String) -> String {
            [
                "v=0",
                "a=group:BUNDLE \(bundle)",
                "m=application 9 UDP/DTLS/SCTP webrtc-datachannel",
                "a=mid:0",
                "a=candidate:1 1 udp 1 1.2.3.4 9 typ host",
                "a=end-of-candidates",
                "m=video 9 UDP/TLS/RTP/SAVPF 102",
                "a=mid:1",
                "a=candidate:1 1 udp 1 1.2.3.4 9 typ host",
                "a=end-of-candidates",
                "m=video 9 UDP/TLS/RTP/SAVPF 102",
                "a=mid:2",
                "a=candidate:1 1 udp 1 1.2.3.4 9 typ host",
                "a=end-of-candidates",
            ].joined(separator: "\r\n")
        }

        let compacted = SDPBundler.bundledCandidates(makeOffer(bundle: "0 1 2"))
        let sections = compacted.components(separatedBy: "\r\nm=")
        XCTAssertTrue(sections[1].contains("a=candidate:"))
        XCTAssertFalse(sections[2].contains("a=candidate:"))
        XCTAssertFalse(sections[3].contains("a=candidate:"))

        let reordered = SDPBundler.bundledCandidates(makeOffer(bundle: "2 0 1")).components(separatedBy: "\r\nm=")
        XCTAssertFalse(reordered[1].contains("a=candidate:"))
        XCTAssertFalse(reordered[2].contains("a=candidate:"))
        XCTAssertTrue(reordered[3].contains("a=candidate:"))

        // Partial bundle left untouched
        let partial = makeOffer(bundle: "0 1")
        XCTAssertEqual(SDPBundler.bundledCandidates(partial), partial)
    }

    func testFitAreaAlignsToFourAndClampsToHostBounds() {
        XCTAssertEqual(DisplayGeometry.fitArea(widthPx: 2360, heightPx: 1640), PixelSize(width: 2360, height: 1640))
        XCTAssertEqual(DisplayGeometry.fitArea(widthPx: 2388, heightPx: 1668), PixelSize(width: 2388, height: 1668))
        let odd = DisplayGeometry.fitArea(widthPx: 1181, heightPx: 821)
        XCTAssertEqual(odd!.width % 4, 0)
        XCTAssertEqual(odd!.height % 4, 0)
        XCTAssertNil(DisplayGeometry.fitArea(widthPx: 0, heightPx: 100))
    }

    func testPencilMathBoundsAndRollDegrees() {
        // Perpendicular stylus -> tilt (0, 0)
        let upright = PencilMath.tiltDegrees(altitudeRadians: .pi / 2, azimuthDX: 1, azimuthDY: 0)
        XCTAssertEqual(upright.tiltX, 0)
        XCTAssertEqual(upright.tiltY, 0)

        // 45 degrees along +X -> tiltX = 45, tiltY = 0
        let tilted = PencilMath.tiltDegrees(altitudeRadians: .pi / 4, azimuthDX: 1, azimuthDY: 0)
        XCTAssertEqual(tilted.tiltX, 45)
        XCTAssertEqual(tilted.tiltY, 0)

        XCTAssertEqual(PencilMath.normalizedPressure(force: 2.0, maximumPossibleForce: 4.0), 0.5)
        XCTAssertEqual(PencilMath.barrelRollDegrees(rollAngleRadians: -.pi / 2), 270.0, accuracy: 0.01)
    }

    func testClockSyncSelectsLowestRTT() {
        var sync = ClockSync(maxSamples: 4)
        sync.recordPong(clientMs: 100, hostUs: 500_000, nowMs: 140) // rtt 40
        sync.recordPong(clientMs: 200, hostUs: 600_000, nowMs: 210) // rtt 10 (best)
        sync.recordPong(clientMs: 300, hostUs: 700_000, nowMs: 350) // rtt 50
        XCTAssertTrue(sync.isSynced)
        XCTAssertEqual(sync.rttMs, 50)
        XCTAssertEqual(sync.clockOffsetUs, 600_000 - 205_000, accuracy: 0.1)
    }

    func testPairedHostRedactsPassInDebugDescription() {
        let host = PairedHost(
            id: "1234567890123456789012",
            name: "Mac mini",
            relayURL: URL(string: "https://verra.example.workers.dev")!,
            hostKey: String(repeating: "A", count: 87),
            pass: "super-secret-pass-value"
        )
        XCTAssertFalse(host.debugDescription.contains("super-secret-pass-value"))
        XCTAssertTrue(host.debugDescription.contains("hasPass: true"))
    }
}
