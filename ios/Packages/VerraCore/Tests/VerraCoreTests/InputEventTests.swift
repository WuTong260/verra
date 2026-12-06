import Foundation
import XCTest
@testable import VerraCore

final class InputEventTests: XCTestCase {
    func testFletcher16MatchesRustAndJS() {
        XCTAssertEqual(fletcher16(Data("abcde".utf8)), 0xC8F0)
        XCTAssertEqual(fletcher16(Data("abcdef".utf8)), 0x2057)
        XCTAssertEqual(fletcher16(Data()), 0)
    }

    func testInputEventRoundTripMatchesVerraProto() {
        let samples: [InputEvent] = [
            .mouseMove(x: 0.25, y: 0.75, stream: 1),
            .mouseDown(button: 2),
            .mouseUp(button: 0),
            .scroll(dx: -3.0, dy: 40.0),
            .keyDown(keycode: MacKeycode.command),
            .keyUp(keycode: MacKeycode.space),
            .mouseMoveBy(dx: 7.0, dy: -3.0),
            .pen(near: true, pressure: 0.5, tiltX: -45, tiltY: 30, twist: 270.0),
            .pen(near: false, pressure: 0.0, tiltX: 0, tiltY: 0, twist: 0.0),
            InputEvent.textEvents(for: "日本")[0],
        ]
        for event in samples {
            let encoded = event.encode()
            XCTAssertEqual(encoded.count, WireConstants.inputEventLen)
            XCTAssertEqual(InputEvent.decode(encoded), event)
        }
    }

    func testPenWireLayoutMatchesRustAndJSByteForByte() {
        // Mirrors verra-proto::tests::pen_wire_layout and proto.test.mjs
        let b = InputEvent.pen(near: true, pressure: 0.5, tiltX: -45, tiltY: 30, twist: 270.0).encode()
        XCTAssertEqual(Array(b.prefix(4)), [11, 1, 0xD3, 0x1E])

        let clamped = InputEvent.pen(near: false, pressure: 3.0, tiltX: 120, tiltY: -120, twist: 0).encode()
        XCTAssertEqual(Array(clamped.prefix(4)), [11, 0, 90, 0xA6])
        if case let .pen(near, pressure, tiltX, tiltY, _) = InputEvent.decode(clamped) {
            XCTAssertFalse(near)
            XCTAssertEqual(pressure, 1.0)
            XCTAssertEqual(tiltX, 90)
            XCTAssertEqual(tiltY, -90)
        } else {
            XCTFail("expected pen event")
        }
    }

    func testTextEventsMatchVerraProtoByteForByte() {
        let events = InputEvent.textEvents(for: "é!")
        XCTAssertEqual(events.count, 1)
        let bytes = Array(events[0].encode())
        XCTAssertEqual(Array(bytes.prefix(5)), [12, UInt8(0x80 | 3), 0xC3, 0xA9, 0x21])
        XCTAssertTrue(bytes.dropFirst(5).allSatisfy { $0 == 0 })
        XCTAssertTrue(InputEvent.textEvents(for: "").isEmpty)

        // Whole characters never split across chunks
        XCTAssertEqual(InputEvent.textEvents(for: "😀😀😀").count, 2)

        for sample in ["a", "café", "中文远程输入测试", "日本語の入力", "👍🏽 ok", "0123456789", "x\ny"] {
            var reader = TextEventReader()
            let pieces = InputEvent.textEvents(for: sample).compactMap { ev in
                InputEvent.decode(ev.encode()).flatMap { reader.push($0) }
            }
            XCTAssertEqual(pieces, [sample])
        }
    }

    func testDatagramCodecMatchesRustAndJSByteForByte() {
        // frame_ack(2, 0xdeadbeef) & waited 12.3 ms
        XCTAssertEqual(Array(DatagramCodec.frameAck(stream: 2, frameID: 0xDEAD_BEEF)), [8, 2, 0, 0, 0xEF, 0xBE, 0xAD, 0xDE])
        XCTAssertEqual(Array(DatagramCodec.frameAck(stream: 1, frameID: 7, waitMs: 12.3)), [8, 1, 123, 0, 7, 0, 0, 0])
        XCTAssertEqual(Array(DatagramCodec.frameAck(stream: 1, frameID: 7, waitMs: 1e9).subdata(in: 2..<4)), [0xFF, 0xFF])

        // nack(2, 0xa1b2c3d4, [1, 0x0203])
        XCTAssertEqual(
            Array(DatagramCodec.nack(stream: 2, frameID: 0xA1B2_C3D4, fragments: [1, 0x0203])),
            [10, 2, 2, 0, 0xD4, 0xC3, 0xB2, 0xA1, 1, 0, 3, 2]
        )

        // opus audio header
        let opus = Data([7, 2, 0, 0, 0xD4, 0xC3, 0xB2, 0xA1, 0x87, 0xD6, 0x12, 0, 0, 0, 0, 0, 0xFC, 1, 2, 3])
        XCTAssertEqual(
            DatagramCodec.readAudioHeader(opus),
            AudioHeader(kind: WireConstants.kindAudioOpus, channels: 2, seq: 0xA1B2_C3D4, captureUs: 1_234_567)
        )

        // cursor position
        var cursorData = Data([9, 1, 3, 0, 7, 0, 0, 0])
        var fx: UInt32 = Float(0.25).bitPattern.littleEndian
        var fy: UInt32 = Float(0.5).bitPattern.littleEndian
        withUnsafeBytes(of: &fx) { cursorData.append(contentsOf: $0) }
        withUnsafeBytes(of: &fy) { cursorData.append(contentsOf: $0) }
        XCTAssertEqual(
            DatagramCodec.readCursor(cursorData),
            CursorPos(stream: 1, flags: 3, shape: 7, x: 0.25, y: 0.5)
        )

        // ping / pong
        let pingData = DatagramCodec.ping(clientMs: 1234.5)
        var pongData = Data(count: 24)
        pongData[0] = WireConstants.kindPong
        pongData.replaceSubrange(8..<16, with: pingData.subdata(in: 8..<16))
        pongData[16] = 99
        XCTAssertEqual(DatagramCodec.readPong(pongData), PongMessage(clientMs: 1234.5, hostUs: 99))
    }
}
