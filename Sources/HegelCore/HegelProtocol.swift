// Hegel IP Control protocol: message parsing and command encoding.
//
// Source: Hegel's "IP Control Codes" sheet for H95, H120, H190, H390, H590 (updated 30.04.2024).
// A control packet is  -[command].[parameter]<CR>   e.g. "-v.50\r" sets volume to 50 %.
// The amplifier answers with packets of the same shape, e.g. "-v.50\r", and answers an invalid
// packet with an error packet "-e.<code>\r". See docs/protocol.md.

import Foundation

/// The byte that ends every packet, in both directions.
public let hegelPacketTerminator: UInt8 = 0x0D  // carriage return, "\r"

/// Valid ranges straight from Hegel's code sheet.
public enum HegelLimits {
    public static let volume: ClosedRange<Int> = 0...100
    public static let resetTimerMinutes: ClosedRange<Int> = 0...255
}

// MARK: - Messages from the amplifier

/// One packet received from the amplifier, already parsed.
public enum HegelMessage: Equatable, Sendable {
    /// `-p.1` on, `-p.0` standby.
    case power(Bool)
    /// `-v.N`, N = 0...100 (percent).
    case volume(Int)
    /// `-m.1` muted, `-m.0` not muted.
    case mute(Bool)
    /// `-i.N`, N = input number (see `HegelModel.inputs`).
    case input(Int)
    /// `-r.N` connection reset in N minutes, or `-r.~` (nil) when the reset timer is stopped.
    case resetTimer(Int?)
    /// `-e.N`: the amplifier rejected a packet. Hegel does not document what the codes mean.
    case error(Int)
    /// Anything we could not make sense of. Kept so it can be logged rather than silently lost.
    case unknown(String)

    /// Parse one packet. `raw` may still carry its terminator or stray whitespace.
    public init(packet raw: String) {
        let packet = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        // Expected shape: "-" + one command letter + "." + parameter.
        guard packet.hasPrefix("-"),
              let dot = packet.firstIndex(of: "."),
              dot > packet.index(after: packet.startIndex)
        else {
            self = .unknown(packet)
            return
        }
        let command = packet[packet.index(after: packet.startIndex)..<dot]
        let parameter = String(packet[packet.index(after: dot)...])

        switch command {
        case "p":
            if let on = Self.flag(parameter) { self = .power(on) } else { self = .unknown(packet) }
        case "m":
            if let on = Self.flag(parameter) { self = .mute(on) } else { self = .unknown(packet) }
        case "v":
            if let level = Int(parameter), HegelLimits.volume.contains(level) {
                self = .volume(level)
            } else {
                self = .unknown(packet)
            }
        case "i":
            if let number = Int(parameter), number >= 1 { self = .input(number) } else { self = .unknown(packet) }
        case "r":
            if parameter == "~" {
                self = .resetTimer(nil)
            } else if let minutes = Int(parameter) {
                self = .resetTimer(minutes)
            } else {
                self = .unknown(packet)
            }
        case "e":
            if let code = Int(parameter) { self = .error(code) } else { self = .unknown(packet) }
        default:
            self = .unknown(packet)
        }
    }

    private static func flag(_ parameter: String) -> Bool? {
        switch parameter {
        case "1": return true
        case "0": return false
        default: return nil
        }
    }
}

// MARK: - Commands to the amplifier

/// Every command in Hegel's code sheet.
public enum HegelCommand: Equatable, Sendable {
    case power(Bool)
    case powerToggle
    case powerQuery

    /// Set volume, percent. Values outside 0...100 are clamped when encoded.
    case volume(Int)
    case volumeUp
    case volumeDown
    case volumeQuery

    case mute(Bool)
    case muteToggle
    case muteQuery

    /// Select input by number. Numbers depend on the model (see `HegelModel.inputs`).
    case input(Int)
    case inputQuery

    /// Ask the amplifier to drop this TCP connection after N minutes unless the timer is
    /// renewed. Hegel recommends sending `-r.3` every 2 minutes, so a controller that vanishes
    /// (crash, sleep, reboot) does not leave a dead connection behind.
    case resetTimer(minutes: Int)
    case resetTimerStop
    case resetTimerQuery

    /// The packet text, without the terminator, e.g. "-v.50".
    public var packet: String {
        switch self {
        case .power(let on): return "-p.\(on ? 1 : 0)"
        case .powerToggle: return "-p.t"
        case .powerQuery: return "-p.?"
        case .volume(let level):
            let clamped = min(max(level, HegelLimits.volume.lowerBound), HegelLimits.volume.upperBound)
            return "-v.\(clamped)"
        case .volumeUp: return "-v.u"
        case .volumeDown: return "-v.d"
        case .volumeQuery: return "-v.?"
        case .mute(let on): return "-m.\(on ? 1 : 0)"
        case .muteToggle: return "-m.t"
        case .muteQuery: return "-m.?"
        case .input(let number): return "-i.\(max(number, 1))"
        case .inputQuery: return "-i.?"
        case .resetTimer(let minutes):
            let clamped = min(max(minutes, HegelLimits.resetTimerMinutes.lowerBound),
                              HegelLimits.resetTimerMinutes.upperBound)
            return "-r.\(clamped)"
        case .resetTimerStop: return "-r.~"
        case .resetTimerQuery: return "-r.?"
        }
    }

    /// The bytes to put on the wire, terminator included.
    public var wireData: Data {
        var data = Data(packet.utf8)
        data.append(hegelPacketTerminator)
        return data
    }

    /// The status queries that together describe the amplifier's state.
    public static let fullStatusQueries: [HegelCommand] = [.powerQuery, .volumeQuery, .muteQuery, .inputQuery]
}
