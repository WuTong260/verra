import Foundation

public enum ControlFramerError: Error, Equatable, Sendable {
    case messageTooLarge(Int)
}

/// Frames and deframes length-prefixed JSON control messages (`[u32 LE length][UTF-8 JSON]`)
/// carried on the `"bi"` reliable DataChannel.
public struct ControlFramer: Sendable {
    private var buffer = Data()

    public init() {}

    /// Encodes a UTF-8 JSON payload with its 4-byte little-endian length prefix.
    public static func frame(payload: Data) -> Data {
        var out = Data(capacity: 4 + payload.count)
        let len = UInt32(payload.count)
        out.append(UInt8(truncatingIfNeeded: len))
        out.append(UInt8(truncatingIfNeeded: len >> 8))
        out.append(UInt8(truncatingIfNeeded: len >> 16))
        out.append(UInt8(truncatingIfNeeded: len >> 24))
        out.append(payload)
        return out
    }

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let payload = try JSONEncoder().encode(value)
        return frame(payload: payload)
    }

    /// Appends an incoming chunk and extracts all complete JSON message payloads.
    public mutating func append(_ chunk: Data) throws -> [Data] {
        buffer.append(chunk)
        var messages: [Data] = []
        while buffer.count >= 4 {
            let b0 = UInt32(buffer[buffer.startIndex])
            let b1 = UInt32(buffer[buffer.startIndex + 1]) << 8
            let b2 = UInt32(buffer[buffer.startIndex + 2]) << 16
            let b3 = UInt32(buffer[buffer.startIndex + 3]) << 24
            let length = Int(b0 | b1 | b2 | b3)
            if length > WireConstants.maxControlMessageBytes {
                buffer.removeAll(keepingCapacity: false)
                throw ControlFramerError.messageTooLarge(length)
            }
            let total = 4 + length
            guard buffer.count >= total else { break }
            let start = buffer.startIndex + 4
            let end = buffer.startIndex + total
            messages.append(Data(buffer[start..<end]))
            buffer.removeFirst(total)
        }
        return messages
    }

    public mutating func reset() {
        buffer.removeAll(keepingCapacity: false)
    }
}
