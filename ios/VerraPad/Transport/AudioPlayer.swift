import AVFoundation
import Foundation
import VerraCore

/// Low-latency 48 kHz stereo audio player supporting both raw s16 LE PCM (`KIND_AUDIO`)
/// and 10 ms Opus packets (`KIND_AUDIO_OPUS`) using Apple's built-in AudioToolbox Opus decoder.
final class VerraAudioPlayer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.verra.ipad.audio", qos: .userInteractive)
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let outputFormat: AVAudioFormat
    private var opusConverter: AVAudioConverter?
    private var isRunning = false
    private var scheduledBuffers = 0
    private let maxQueuedBuffers = 10

    init() {
        self.outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(WireConstants.audioSampleRate),
            channels: 2,
            interleaved: false
        )!
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: outputFormat)
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try session.setPreferredSampleRate(Double(WireConstants.audioSampleRate))
                try session.setPreferredIOBufferDuration(0.005)
                try session.setActive(true)
                try self.engine.start()
                self.playerNode.play()
                self.isRunning = true
            } catch {
                self.isRunning = false
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.playerNode.stop()
            self.engine.stop()
            self.opusConverter = nil
            self.scheduledBuffers = 0
            self.isRunning = false
        }
    }

    func enqueueDatagram(_ data: Data) {
        guard let header = DatagramCodec.readAudioHeader(data) else { return }
        let payload = data.subdata(in: WireConstants.audioHeaderLen..<data.count)
        guard !payload.isEmpty else { return }

        queue.async { [weak self] in
            guard let self, self.isRunning else { return }
            if self.scheduledBuffers >= self.maxQueuedBuffers {
                return
            }
            if header.kind == WireConstants.kindAudio {
                self.playPCM(payload, channels: Int(max(1, min(2, header.channels))))
            } else if header.kind == WireConstants.kindAudioOpus {
                self.playOpus(payload, channels: Int(max(1, min(2, header.channels))))
            }
        }
    }

    private func playPCM(_ payload: Data, channels: Int) {
        let sampleCount = payload.count / 2
        let frameCount = sampleCount / channels
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: AVAudioFrameCount(frameCount)),
              let left = buffer.floatChannelData?[0],
              let right = buffer.floatChannelData?[1] else {
            return
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        let scale: Float = 1.0 / 32768.0
        payload.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            if channels == 2 {
                for i in 0..<frameCount {
                    left[i] = Float(Int16(littleEndian: samples[i * 2])) * scale
                    right[i] = Float(Int16(littleEndian: samples[i * 2 + 1])) * scale
                }
            } else {
                for i in 0..<frameCount {
                    let s = Float(Int16(littleEndian: samples[i])) * scale
                    left[i] = s
                    right[i] = s
                }
            }
        }
        schedule(buffer)
    }

    private func playOpus(_ payload: Data, channels: Int) {
        if opusConverter == nil {
            var asbd = AudioStreamBasicDescription(
                mSampleRate: Double(WireConstants.audioSampleRate),
                mFormatID: kAudioFormatOpus,
                mFormatFlags: 0,
                mBytesPerPacket: 0,
                mFramesPerPacket: UInt32(WireConstants.opusFramesPerPacket),
                mBytesPerFrame: 0,
                mChannelsPerFrame: UInt32(channels),
                mBitsPerChannel: 0,
                mReserved: 0
            )
            if let opusFormat = AVAudioFormat(streamDescription: &asbd) {
                opusConverter = AVAudioConverter(from: opusFormat, to: outputFormat)
            }
        }
        guard let converter = opusConverter,
              let outputBuffer = AVAudioPCMBuffer(
                  pcmFormat: outputFormat,
                  frameCapacity: AVAudioFrameCount(WireConstants.opusFramesPerPacket)
              ) else {
            return
        }

        let inputBuffer = AVAudioCompressedBuffer(
            format: converter.inputFormat,
            packetCapacity: 1,
            maximumPacketSize: payload.count
        )
        inputBuffer.byteLength = UInt32(payload.count)
        inputBuffer.packetCount = 1
        payload.withUnsafeBytes { raw in
            if let src = raw.baseAddress {
                memcpy(inputBuffer.data, src, payload.count)
            }
        }
        inputBuffer.packetDescriptions?[0] = AudioStreamPacketDescription(
            mStartOffset: 0,
            mVariableFramesInPacket: 0,
            mDataByteSize: UInt32(payload.count)
        )

        var consumed = false
        var error: NSError?
        let status = converter.convert(to: outputBuffer, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return inputBuffer
        }
        if status == .haveData && outputBuffer.frameLength > 0 {
            schedule(outputBuffer)
        }
    }

    private func schedule(_ buffer: AVAudioPCMBuffer) {
        scheduledBuffers += 1
        playerNode.scheduleBuffer(buffer) { [weak self] in
            self?.queue.async {
                self?.scheduledBuffers = max(0, (self?.scheduledBuffers ?? 1) - 1)
            }
        }
    }
}
