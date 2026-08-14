import Foundation
import Network

/// Wire protocol shared by the iPhone sender and the Mac receiver.
///
/// Framing: each audio chunk is sent as
///   [4-byte big-endian UInt32 byte length][mono Int16LE PCM samples]
/// over a single long-lived TCP connection. No encryption or auth —
/// this is meant for trusted local-network use only.
enum MicBridgeProtocol {
    static let serviceType = "_micbridge._tcp"
    static let serviceDomain = "local."
    static let tcpPort: UInt16 = 51823

    static let sampleRate: Double = 48000
    static let channelCount: AVAudioChannelCountLike = 1

    static let lengthPrefixSize = 4
}

// Avoids importing AVFAudio just for the channel-count type in this file.
typealias AVAudioChannelCountLike = UInt32

enum FrameCodec {
    static func encode(_ payload: Data) -> Data {
        var length = UInt32(payload.count).bigEndian
        var packet = Data(bytes: &length, count: MicBridgeProtocol.lengthPrefixSize)
        packet.append(payload)
        return packet
    }
}

/// Reassembles length-prefixed frames from a byte stream that may arrive
/// split or coalesced across multiple `NWConnection.receive` callbacks.
final class FrameReassembler {
    private var buffer = Data()

    /// Feeds newly-received bytes in and returns any complete frames found.
    func feed(_ data: Data) -> [Data] {
        buffer.append(data)
        var frames: [Data] = []

        while true {
            guard buffer.count >= MicBridgeProtocol.lengthPrefixSize else { break }

            let lengthBytes = buffer.prefix(MicBridgeProtocol.lengthPrefixSize)
            let length = lengthBytes.withUnsafeBytes { rawBuffer -> UInt32 in
                let value = rawBuffer.load(as: UInt32.self)
                return UInt32(bigEndian: value)
            }

            let totalNeeded = MicBridgeProtocol.lengthPrefixSize + Int(length)
            guard buffer.count >= totalNeeded else { break }

            let payload = buffer.subdata(in: MicBridgeProtocol.lengthPrefixSize..<totalNeeded)
            frames.append(payload)
            buffer.removeSubrange(0..<totalNeeded)
        }

        return frames
    }
}
