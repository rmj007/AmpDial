// Splits the TCP byte stream from the amplifier into packets.
//
// TCP does not preserve message boundaries: one read can hold half a packet, or several.
// The framer keeps the leftover bytes between reads and hands back only complete packets.

import Foundation

public struct PacketFramer: Sendable {
    /// A packet longer than this without a terminator is not a Hegel packet. The buffer is
    /// dropped so a misbehaving device cannot make it grow without limit.
    public static let maxPacketLength = 256

    private var buffer = Data()

    public init() {}

    /// Add newly received bytes; return every packet completed by them, in order.
    /// Packets end at CR. LF is treated as a terminator too, in case a firmware sends CRLF,
    /// and empty packets (e.g. the LF of a CRLF) are skipped.
    public mutating func append(_ bytes: Data) -> [String] {
        buffer.append(bytes)
        var packets: [String] = []

        while let end = buffer.firstIndex(where: { $0 == 0x0D || $0 == 0x0A }) {
            let packetBytes = buffer[buffer.startIndex..<end]
            buffer.removeSubrange(buffer.startIndex...end)
            if !packetBytes.isEmpty {
                // Hegel packets are ASCII. Undecodable bytes become U+FFFD, and the packet then
                // parses as .unknown instead of crashing.
                packets.append(String(decoding: packetBytes, as: UTF8.self))
            }
        }

        if buffer.count > Self.maxPacketLength {
            buffer.removeAll()
        }
        return packets
    }

    /// Forget any partial packet, e.g. after a reconnect.
    public mutating func reset() {
        buffer.removeAll()
    }
}
