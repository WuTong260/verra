import Foundation

/// Fixed-size 12-byte little-endian input events mirrored from `verra_proto::InputEvent`.
public enum InputEvent: Equatable, Sendable {
    case mouseMove(x: Float, y: Float, stream: UInt8 = 0)
    case mouseDown(button: UInt8)
    case mouseUp(button: UInt8)
    case scroll(dx: Float, dy: Float)
    case keyDown(keycode: UInt16)
    case keyUp(keycode: UInt16)
    case gamepad(pad: UInt8, kind: UInt8, index: UInt16, value: Float)
    case mouseMoveBy(dx: Float, dy: Float)
    case pen(near: Bool, pressure: Float, tiltX: Int8, tiltY: Int8, twist: Float)
    case text(length: UInt8, last: Bool, bytes: [UInt8])

    /// Encodes this event into an exact 12-byte little-endian wire payload.
    public func encode() -> Data {
        var out = Data(count: WireConstants.inputEventLen)
        out.withUnsafeMutableBytes { raw in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            switch self {
            case let .text(length, last, bytes):
                let clampedLen = min(Int(length), WireConstants.textChunk)
                ptr[0] = 12
                ptr[1] = UInt8(clampedLen) | (last ? WireConstants.textLastFlag : 0)
                let copyCount = min(clampedLen, bytes.count)
                for i in 0..<copyCount {
                    ptr[2 + i] = bytes[i]
                }
                return

            case let .mouseMove(x, y, stream):
                Self.writeStandard(ptr: ptr, kind: 1, button: stream, keycode: 0, a: x, b: y)
            case let .mouseDown(button):
                Self.writeStandard(ptr: ptr, kind: 2, button: button, keycode: 0, a: 0, b: 0)
            case let .mouseUp(button):
                Self.writeStandard(ptr: ptr, kind: 3, button: button, keycode: 0, a: 0, b: 0)
            case let .scroll(dx, dy):
                Self.writeStandard(ptr: ptr, kind: 4, button: 0, keycode: 0, a: dx, b: dy)
            case let .keyDown(keycode):
                Self.writeStandard(ptr: ptr, kind: 5, button: 0, keycode: keycode, a: 0, b: 0)
            case let .keyUp(keycode):
                Self.writeStandard(ptr: ptr, kind: 6, button: 0, keycode: keycode, a: 0, b: 0)
            case let .gamepad(pad, kind, index, value):
                Self.writeStandard(ptr: ptr, kind: 7 + min(kind, 2), button: pad, keycode: index, a: value, b: 0)
            case let .mouseMoveBy(dx, dy):
                Self.writeStandard(ptr: ptr, kind: 10, button: 0, keycode: 0, a: dx, b: dy)
            case let .pen(near, pressure, tiltX, tiltY, twist):
                let clampedTiltX = max(Int8(-90), min(Int8(90), tiltX))
                let clampedTiltY = max(Int8(-90), min(Int8(90), tiltY))
                let packedTilt = UInt16(UInt8(bitPattern: clampedTiltX))
                    | (UInt16(UInt8(bitPattern: clampedTiltY)) << 8)
                let clampedPressure = max(Float(0), min(Float(1), pressure))
                Self.writeStandard(
                    ptr: ptr,
                    kind: 11,
                    button: near ? 1 : 0,
                    keycode: packedTilt,
                    a: clampedPressure,
                    b: twist
                )
            }
        }
        return out
    }

    public static func decode(_ data: Data) -> InputEvent? {
        guard data.count == WireConstants.inputEventLen else { return nil }
        let bytes = [UInt8](data)
        let kind = bytes[0]
        let button = bytes[1]
        let keycode = UInt16(bytes[2]) | (UInt16(bytes[3]) << 8)
        let aBits = UInt32(bytes[4]) | (UInt32(bytes[5]) << 8) | (UInt32(bytes[6]) << 16) | (UInt32(bytes[7]) << 24)
        let bBits = UInt32(bytes[8]) | (UInt32(bytes[9]) << 8) | (UInt32(bytes[10]) << 16) | (UInt32(bytes[11]) << 24)
        let a = Float(bitPattern: aBits)
        let b = Float(bitPattern: bBits)

        switch kind {
        case 1: return .mouseMove(x: a, y: b, stream: button)
        case 2: return .mouseDown(button: button)
        case 3: return .mouseUp(button: button)
        case 4: return .scroll(dx: a, dy: b)
        case 5: return .keyDown(keycode: keycode)
        case 6: return .keyUp(keycode: keycode)
        case 7...9: return .gamepad(pad: button, kind: kind - 7, index: keycode, value: a)
        case 10: return .mouseMoveBy(dx: a, dy: b)
        case 11:
            let tx = Int8(bitPattern: UInt8(truncatingIfNeeded: keycode))
            let ty = Int8(bitPattern: UInt8(truncatingIfNeeded: keycode >> 8))
            return .pen(near: button != 0, pressure: max(0, min(1, a)), tiltX: tx, tiltY: ty, twist: b)
        case 12:
            let len = button & ~WireConstants.textLastFlag
            guard Int(len) <= WireConstants.textChunk else { return nil }
            let last = (button & WireConstants.textLastFlag) != 0
            return .text(length: len, last: last, bytes: Array(bytes[2..<12]))
        default:
            return nil
        }
    }

    /// Encodes UTF-8 text into `InputEvent.text` chunks without splitting Unicode scalars.
    /// Mirrors `verra_proto::text_events` byte for byte.
    public static func textEvents(for text: String) -> [InputEvent] {
        let scalars = Array(text.unicodeScalars)
        guard !scalars.isEmpty else { return [] }

        var events: [InputEvent] = []
        var chunk = [UInt8](repeating: 0, count: WireConstants.textChunk)
        var chunkLen = 0
        var pieceLen = 0

        for i in scalars.indices {
            let utf8 = Array(String(scalars[i]).utf8)
            for b in utf8 {
                chunk[chunkLen] = b
                chunkLen += 1
            }
            pieceLen += utf8.count

            let nextLen = (i + 1 < scalars.count) ? String(scalars[i + 1]).utf8.count : 0
            let endsPiece = nextLen == 0 || (pieceLen + nextLen > WireConstants.maxTextBytes)
            if endsPiece || (chunkLen + nextLen > WireConstants.textChunk) {
                events.append(.text(length: UInt8(chunkLen), last: endsPiece, bytes: chunk))
                chunk = [UInt8](repeating: 0, count: WireConstants.textChunk)
                chunkLen = 0
                if endsPiece {
                    pieceLen = 0
                }
            }
        }
        return events
    }

    private static func writeStandard(
        ptr: UnsafeMutablePointer<UInt8>,
        kind: UInt8,
        button: UInt8,
        keycode: UInt16,
        a: Float,
        b: Float
    ) {
        ptr[0] = kind
        ptr[1] = button
        ptr[2] = UInt8(truncatingIfNeeded: keycode)
        ptr[3] = UInt8(truncatingIfNeeded: keycode >> 8)
        let aBits = a.bitPattern
        ptr[4] = UInt8(truncatingIfNeeded: aBits)
        ptr[5] = UInt8(truncatingIfNeeded: aBits >> 8)
        ptr[6] = UInt8(truncatingIfNeeded: aBits >> 16)
        ptr[7] = UInt8(truncatingIfNeeded: aBits >> 24)
        let bBits = b.bitPattern
        ptr[8] = UInt8(truncatingIfNeeded: bBits)
        ptr[9] = UInt8(truncatingIfNeeded: bBits >> 8)
        ptr[10] = UInt8(truncatingIfNeeded: bBits >> 16)
        ptr[11] = UInt8(truncatingIfNeeded: bBits >> 24)
    }
}

/// Reassembles `InputEvent.text` chunks back into UTF-8 strings (mirrors `verra_proto::TextReader`).
public struct TextEventReader: Sendable {
    private var buffer: [UInt8] = []
    private var overflow = false

    public init() {}

    public mutating func push(_ event: InputEvent) -> String? {
        guard case let .text(length, last, bytes) = event else { return nil }
        let len = min(Int(length), WireConstants.textChunk)
        if buffer.count + len > WireConstants.maxTextBytes {
            overflow = true
            buffer.removeAll(keepingCapacity: true)
        }
        if !overflow {
            buffer.append(contentsOf: bytes.prefix(len))
        }
        guard last else { return nil }
        let assembled = buffer
        buffer.removeAll(keepingCapacity: true)
        if overflow {
            overflow = false
            return nil
        }
        guard !assembled.isEmpty else { return nil }
        return String(bytes: assembled, encoding: .utf8)
    }
}

/// Fletcher-16 (mod 255), mirrored byte-for-byte from `verra_proto::fletcher16`.
public func fletcher16(_ data: Data) -> UInt16 {
    var a: UInt32 = 0
    var b: UInt32 = 0
    data.withUnsafeBytes { raw in
        let bytes = raw.bindMemory(to: UInt8.self)
        var i = 0
        while i < bytes.count {
            let end = min(i + 4096, bytes.count)
            while i < end {
                a += UInt32(bytes[i])
                b += a
                i += 1
            }
            a %= 255
            b %= 255
        }
    }
    return UInt16((b << 8) | a)
}
