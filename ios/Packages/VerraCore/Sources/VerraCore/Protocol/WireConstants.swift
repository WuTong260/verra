import Foundation

/// Wire format constants mirrored byte-for-byte from `crates/verra-proto/src/lib.rs`
/// and `crates/verra-host/src/control.rs`.
public enum WireConstants {
    // Unreliable datagram kinds (DataChannel "d")
    public static let kindVideo: UInt8 = 1
    public static let kindPing: UInt8 = 2
    public static let kindPong: UInt8 = 3
    public static let kindKeyframeRequest: UInt8 = 4
    public static let kindAudio: UInt8 = 5
    public static let kindMic: UInt8 = 6
    public static let kindAudioOpus: UInt8 = 7
    public static let kindFrameAck: UInt8 = 8
    public static let kindCursor: UInt8 = 9
    public static let kindNack: UInt8 = 10

    // Video flags
    public static let flagKeyframe: UInt8 = 1
    public static let flagHEVC: UInt8 = 2
    public static let flagRefresh: UInt8 = 4
    public static let flagRetransmit: UInt8 = 8
    public static let streamShift: UInt8 = 4
    public static let maxStreams: Int = 4

    // Cursor flags
    public static let cursorVisible: UInt8 = 1
    public static let cursorYours: UInt8 = 2
    public static let cursorBaked: UInt8 = 4
    public static let cursorOffStream: UInt8 = 0xFF

    // Fixed lengths
    public static let videoHeaderLen = 20
    public static let audioHeaderLen = 16
    public static let cursorLen = 16
    public static let frameAckLen = 8
    public static let frameAckWaitUs: UInt64 = 100
    public static let nackHeaderLen = 8
    public static let inputEventLen = 12
    public static let textChunk = inputEventLen - 2
    public static let maxTextBytes = 4096
    public static let textLastFlag: UInt8 = 0x80

    // Unidirectional stream type tags (first byte on DataChannel "uni")
    public static let streamInput: UInt8 = 0x49      // 'I'
    public static let streamFile: UInt8 = 0x46       // 'F'
    public static let streamLossless: UInt8 = 0x50   // 'P'
    public static let streamClipboard: UInt8 = 0x43  // 'C'

    // Audio constants
    public static let audioSampleRate: UInt32 = 48_000
    public static let audioFramesPerPacket = 240
    public static let opusFramesPerPacket = 480

    // Control stream framing guard
    public static let maxControlMessageBytes = 16 << 20
}
