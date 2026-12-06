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

    func testSignalHelloTurnDetectionAndDiagnostics() {
        let stunOnly = SignalHello(
            online: true,
            iceServers: [ICEServerConfig(urls: ["stun:stun.cloudflare.com:3478"])]
        )
        XCTAssertFalse(stunOnly.hasTurnServer)

        let withTurn = SignalHello(
            online: true,
            iceServers: [
                ICEServerConfig(urls: ["stun:stun.cloudflare.com:3478"]),
                ICEServerConfig(urls: ["turns:turn.cloudflare.com:5349?transport=tcp"], username: "u", credential: "c"),
            ]
        )
        XCTAssertTrue(withTurn.hasTurnServer)

        XCTAssertFalse((SignalingError.signalingUnreachable.errorDescription ?? "").isEmpty)
        XCTAssertTrue((SignalingError.signalingUnreachable.errorDescription ?? "").contains("VPN"))
        XCTAssertTrue((SignalingError.p2pBlockedWithoutTurn.errorDescription ?? "").contains("TURN"))
        XCTAssertFalse((SignalingError.turnConnectionUnstable.errorDescription ?? "").isEmpty)
        XCTAssertFalse((SignalingError.hostOffline.errorDescription ?? "").isEmpty)
        XCTAssertFalse((SignalingError.hostUnresponsive.errorDescription ?? "").isEmpty)
    }

    func testDisplayPickerSortingNamingAndCycling() {
        let rightExt = DisplayInfo(
            id: 30, width: 2560, height: 1440, x: 1920, y: 0,
            pointsWidth: 2560, pointsHeight: 1440, main: false, builtin: false
        )
        let leftExt = DisplayInfo(
            id: 20, width: 3840, height: 2160, x: -1920, y: 0,
            pointsWidth: 1920, pointsHeight: 1080, main: false, builtin: false
        )
        let mainBuiltin = DisplayInfo(
            id: 10, width: 3024, height: 1964, x: 0, y: 0,
            pointsWidth: 1512, pointsHeight: 982, main: true, builtin: true
        )
        let tieXHigherId = DisplayInfo(
            id: 40, width: 1920, height: 1080, x: 1920, y: 0,
            pointsWidth: 1920, pointsHeight: 1080, main: false, builtin: false
        )

        let unsorted = [tieXHigherId, rightExt, leftExt, mainBuiltin]
        let sorted = DisplayPickerHelper.sortedDisplays(unsorted)
        // Main first, then x ascending (-1920 -> 1920), then id ascending (30 -> 40)
        XCTAssertEqual(sorted.map(\.id), [10, 20, 30, 40])

        // Labels in Chinese and English
        XCTAssertEqual(DisplayPickerHelper.label(for: mainBuiltin, in: unsorted, isZh: true), "内建显示器")
        XCTAssertEqual(DisplayPickerHelper.label(for: mainBuiltin, in: unsorted, isZh: false), "Built-in Display")
        XCTAssertEqual(DisplayPickerHelper.label(for: leftExt, in: unsorted, isZh: true), "外接显示器 2")
        XCTAssertEqual(DisplayPickerHelper.label(for: leftExt, in: unsorted, isZh: false), "External Display 2")
        XCTAssertEqual(DisplayPickerHelper.label(for: rightExt, in: unsorted, isZh: true), "外接显示器 3")

        // Non-builtin main display label (e.g. Mac mini)
        let macMiniMain = DisplayInfo(
            id: 1, width: 3840, height: 2160, x: 0, y: 0,
            pointsWidth: 1920, pointsHeight: 1080, main: true, builtin: false
        )
        XCTAssertEqual(DisplayPickerHelper.label(for: macMiniMain, in: [macMiniMain, rightExt], isZh: true), "主显示器")
        XCTAssertEqual(DisplayPickerHelper.label(for: macMiniMain, in: [macMiniMain, rightExt], isZh: false), "Main Display")
        XCTAssertEqual(DisplayPickerHelper.detailText(for: macMiniMain, isZh: false), "3840×2160 (1920×1080 pt)")
        XCTAssertEqual(DisplayPickerHelper.detailText(for: rightExt, isZh: false), "2560×1440")
        XCTAssertEqual(
            DisplayPickerHelper.switchedToast(for: rightExt, in: [macMiniMain, rightExt], isZh: true),
            "已切换至 外接显示器 2 (2560×1440)"
        )
        XCTAssertEqual(
            DisplayPickerHelper.switchedToast(for: rightExt, in: [macMiniMain, rightExt], isZh: false),
            "Switched to External Display 2 (2560×1440)"
        )

        // Cycling edge cases: empty & single display -> nil
        XCTAssertNil(DisplayPickerHelper.nextDisplayId(displays: [], currentStreamId: nil))
        XCTAssertNil(DisplayPickerHelper.nextDisplayId(displays: [macMiniMain], currentStreamId: 1))

        // 2-display ping-pong cycle
        let pair = [rightExt, macMiniMain]
        XCTAssertEqual(DisplayPickerHelper.nextDisplayId(displays: pair, currentStreamId: 1), 30)
        XCTAssertEqual(DisplayPickerHelper.nextDisplayId(displays: pair, currentStreamId: 30), 1)
        XCTAssertEqual(DisplayPickerHelper.nextDisplayId(displays: pair, currentStreamId: nil), 30)
        XCTAssertEqual(DisplayPickerHelper.nextDisplayId(displays: pair, currentStreamId: 999), 1)

        // 3-display wrap-around cycle
        let trio = [rightExt, leftExt, mainBuiltin]
        XCTAssertEqual(DisplayPickerHelper.nextDisplayId(displays: trio, currentStreamId: 10), 20)
        XCTAssertEqual(DisplayPickerHelper.nextDisplayId(displays: trio, currentStreamId: 20), 30)
        XCTAssertEqual(DisplayPickerHelper.nextDisplayId(displays: trio, currentStreamId: 30), 10)

        // Active display ID fallback
        XCTAssertEqual(DisplayPickerHelper.activeDisplayId(displays: pair, streams: [rightExt]), 30)
        XCTAssertEqual(DisplayPickerHelper.activeDisplayId(displays: pair, streams: []), 1)
    }
}
