import Foundation

public struct VideoHeader: Equatable, Sendable {
    public let flags: UInt8
    public let stream: UInt8
    public let fragIdx: UInt16
    public let fragCount: UInt16
    public let checksum: UInt16
    public let frameID: UInt32
    public let captureUs: UInt64

    public var isKeyframe: Bool { (flags & WireConstants.flagKeyframe) != 0 }
    public var isHEVC: Bool { (flags & WireConstants.flagHEVC) != 0 }
    public var isRefresh: Bool { (flags & WireConstants.flagRefresh) != 0 }
}

public struct AudioHeader: Equatable, Sendable {
    public let kind: UInt8
    public let channels: UInt8
    public let seq: UInt32
    public let captureUs: UInt64
}

public struct CursorPos: Equatable, Sendable {
    public let stream: UInt8
    public let flags: UInt8
    public let shape: UInt32
    public let x: Float
    public let y: Float

    public var isVisible: Bool { (flags & WireConstants.cursorVisible) != 0 }
    public var isYours: Bool { (flags & WireConstants.cursorYours) != 0 }
    public var isBaked: Bool { (flags & WireConstants.cursorBaked) != 0 }
}

public struct PongMessage: Equatable, Sendable {
    public let clientMs: Double
    public let hostUs: UInt64
}

/// Encodes and decodes unreliable `verra-proto` datagrams carried over DataChannel `"d"`.
public enum DatagramCodec {
    public static func ping(clientMs: Double) -> Data {
        var out = Data(count: 16)
        out[0] = WireConstants.kindPing
        writeUInt64LE(clientMs.bitPattern, to: &out, at: 8)
        return out
    }

    public static func readPong(_ data: Data) -> PongMessage? {
        guard data.count >= 24, data[data.startIndex] == WireConstants.kindPong else { return nil }
        let clientBits = readUInt64LE(data, at: 8)
        let hostUs = readUInt64LE(data, at: 16)
        return PongMessage(clientMs: Double(bitPattern: clientBits), hostUs: hostUs)
    }

    public static func keyframeRequest(stream: UInt8) -> Data {
        Data([WireConstants.kindKeyframeRequest, stream])
    }

    public static func frameAck(stream: UInt8, frameID: UInt32, waitMs: Double = 0) -> Data {
        var out = Data(count: WireConstants.frameAckLen)
        out[0] = WireConstants.kindFrameAck
        out[1] = stream
        let waitUnits: UInt16
        if waitMs.isFinite && waitMs > 0 {
            let scaled = (waitMs * 1000.0 / Double(WireConstants.frameAckWaitUs)).rounded()
            waitUnits = UInt16(min(Double(UInt16.max), scaled))
        } else {
            waitUnits = 0
        }
        writeUInt16LE(waitUnits, to: &out, at: 2)
        writeUInt32LE(frameID, to: &out, at: 4)
        return out
    }

    public static func nack(stream: UInt8, frameID: UInt32, fragments: [UInt16] = []) -> Data {
        var out = Data(count: WireConstants.nackHeaderLen + fragments.count * 2)
        out[0] = WireConstants.kindNack
        out[1] = stream
        writeUInt16LE(UInt16(fragments.count), to: &out, at: 2)
        writeUInt32LE(frameID, to: &out, at: 4)
        for (i, frag) in fragments.enumerated() {
            writeUInt16LE(frag, to: &out, at: WireConstants.nackHeaderLen + i * 2)
        }
        return out
    }

    public static func readVideoHeader(_ data: Data) -> VideoHeader? {
        guard data.count >= WireConstants.videoHeaderLen,
              data[data.startIndex] == WireConstants.kindVideo else {
            return nil
        }
        let rawFlags = data[data.startIndex + 1]
        return VideoHeader(
            flags: rawFlags & 0x0F,
            stream: rawFlags >> WireConstants.streamShift,
            fragIdx: readUInt16LE(data, at: 2),
            fragCount: readUInt16LE(data, at: 4),
            checksum: readUInt16LE(data, at: 6),
            frameID: readUInt32LE(data, at: 8),
            captureUs: readUInt64LE(data, at: 12)
        )
    }

    public static func readAudioHeader(_ data: Data) -> AudioHeader? {
        guard data.count >= WireConstants.audioHeaderLen else { return nil }
        let kind = data[data.startIndex]
        guard kind == WireConstants.kindAudio
            || kind == WireConstants.kindMic
            || kind == WireConstants.kindAudioOpus else {
            return nil
        }
        return AudioHeader(
            kind: kind,
            channels: data[data.startIndex + 1],
            seq: readUInt32LE(data, at: 4),
            captureUs: readUInt64LE(data, at: 8)
        )
    }

    public static func readCursor(_ data: Data) -> CursorPos? {
        guard data.count >= WireConstants.cursorLen,
              data[data.startIndex] == WireConstants.kindCursor else {
            return nil
        }
        return CursorPos(
            stream: data[data.startIndex + 1],
            flags: data[data.startIndex + 2],
            shape: readUInt32LE(data, at: 4),
            x: Float(bitPattern: readUInt32LE(data, at: 8)),
            y: Float(bitPattern: readUInt32LE(data, at: 12))
        )
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        let base = data.startIndex + offset
        return UInt16(data[base]) | (UInt16(data[base + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        let base = data.startIndex + offset
        return UInt32(data[base])
            | (UInt32(data[base + 1]) << 8)
            | (UInt32(data[base + 2]) << 16)
            | (UInt32(data[base + 3]) << 24)
    }

    private static func readUInt64LE(_ data: Data, at offset: Int) -> UInt64 {
        let lo = UInt64(readUInt32LE(data, at: offset))
        let hi = UInt64(readUInt32LE(data, at: offset + 4))
        return lo | (hi << 32)
    }

    private static func writeUInt16LE(_ value: UInt16, to data: inout Data, at offset: Int) {
        data[offset] = UInt8(truncatingIfNeeded: value)
        data[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
    }

    private static func writeUInt32LE(_ value: UInt32, to data: inout Data, at offset: Int) {
        data[offset] = UInt8(truncatingIfNeeded: value)
        data[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
        data[offset + 2] = UInt8(truncatingIfNeeded: value >> 16)
        data[offset + 3] = UInt8(truncatingIfNeeded: value >> 24)
    }

    private static func writeUInt64LE(_ value: UInt64, to data: inout Data, at offset: Int) {
        writeUInt32LE(UInt32(truncatingIfNeeded: value), to: &data, at: offset)
        writeUInt32LE(UInt32(truncatingIfNeeded: value >> 32), to: &data, at: offset + 4)
    }
}
