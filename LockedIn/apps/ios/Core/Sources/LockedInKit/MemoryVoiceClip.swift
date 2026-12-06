import Foundation

/// The same bounded mono PCM container the web client and server use.
public struct MemoryVoiceClip: Equatable, Sendable {
    public static let sampleRate = 16_000
    public static let minFrames = 4_000
    public static let maxFrames = 160_000
    public let wav: Data
    public var durationMs: Int { Int((Double(wav.count - 44) * 1000 / 32_000).rounded()) }

    public init(samples: [Int16]) throws {
        guard (Self.minFrames...Self.maxFrames).contains(samples.count) else { throw LockedInError.invalidMemoryVoice }
        var data = Self.header(payloadBytes: samples.count * 2)
        data.reserveCapacity(44 + samples.count * 2)
        for sample in samples { data.appendLittleEndian(sample) }
        wav = data
    }

    public init(wav: Data) throws {
        let bytes = wav.count - 44
        guard (Self.minFrames * 2...Self.maxFrames * 2).contains(bytes), bytes.isMultiple(of: 2),
              wav.prefix(44) == Self.header(payloadBytes: bytes) else { throw LockedInError.invalidMemoryVoice }
        self.wav = wav
    }

    public static let sample: Self = {
        let notes = (0..<12_000).map { frame -> Int16 in
            let t = Double(frame) / Double(sampleRate)
            let pitch = t < 0.375 ? 392.0 : 523.25
            let envelope = min(1.0, min(t * 40, (0.75 - t) * 12))
            return Int16(sin(2 * .pi * pitch * t) * envelope * 5000)
        }
        // The generated clip is always 750 ms, within the encoder's limits.
        return try! .init(samples: notes)
    }()

    private static func header(payloadBytes: Int) -> Data {
        var bytes = Data("RIFF".utf8)
        bytes.appendLittleEndian(UInt32(36 + payloadBytes))
        bytes.append(contentsOf: "WAVEfmt ".utf8)
        bytes.appendLittleEndian(UInt32(16))
        bytes.appendLittleEndian(UInt16(1)) // PCM
        bytes.appendLittleEndian(UInt16(1)) // mono
        bytes.appendLittleEndian(UInt32(sampleRate))
        bytes.appendLittleEndian(UInt32(sampleRate * 2))
        bytes.appendLittleEndian(UInt16(2))
        bytes.appendLittleEndian(UInt16(16))
        bytes.append(contentsOf: "data".utf8)
        bytes.appendLittleEndian(UInt32(payloadBytes))
        return bytes
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { append(contentsOf: $0) }
    }
}
