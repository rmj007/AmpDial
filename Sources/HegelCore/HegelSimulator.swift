// A software stand-in for a Hegel IP Control amplifier.
//
// It accepts the same packets and gives the same replies as the H190 observed on 2026-12-10
// (see docs/protocol.md), including the status burst on power-on and "-e.2" for anything
// invalid. Used by:
//   - Demo mode in the app (SimulatedLink), so App Review and people without the hardware can
//     try every control;
//   - HegelChecks, which runs the real network code against it over TCP.

import Foundation

public struct HegelSimulator: Sendable {
    /// The reply to any invalid packet, as sent by the real amplifier.
    public static let errorPacket = "-e.2"

    public let model: HegelModel
    public private(set) var power: Bool
    public private(set) var volume: Int
    public private(set) var muted: Bool
    public private(set) var input: Int
    public private(set) var resetTimer: Int?

    public init(model: HegelModel = .h190, power: Bool = false, volume: Int = 30,
                muted: Bool = false, input: Int = 2) {
        self.model = model
        self.power = power
        self.volume = min(max(volume, 0), 100)
        self.muted = muted
        self.input = min(max(input, 1), model.inputs.count)
        self.resetTimer = nil
    }

    /// Handle one packet from a controller and return the packets the amplifier sends back.
    /// (A real amplifier sends these to every connected controller.)
    public mutating func respond(to raw: String) -> [String] {
        let packet = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(packet)
        // Shape: "-" + one letter + "." + parameter
        guard chars.count >= 4, chars[0] == "-", chars[2] == "." else { return [Self.errorPacket] }
        let command = chars[1]
        let parameter = String(chars[3...])

        switch command {
        case "p":
            let wasOn = power
            switch parameter {
            case "1": power = true
            case "0": power = false
            case "t": power.toggle()
            case "?": break
            default: return [Self.errorPacket]
            }
            if power && !wasOn {
                // Like the real amp: after waking it reports its whole state.
                return ["-p.1", volumePacket, mutePacket, inputPacket]
            }
            return [powerPacket]

        case "v":
            switch parameter {
            case "u": volume = min(volume + 1, 100)
            case "d": volume = max(volume - 1, 0)
            case "?": break
            default:
                guard let level = Int(parameter), HegelLimits.volume.contains(level) else { return [Self.errorPacket] }
                volume = level
            }
            return [volumePacket]

        case "m":
            switch parameter {
            case "1": muted = true
            case "0": muted = false
            case "t": muted.toggle()
            case "?": break
            default: return [Self.errorPacket]
            }
            return [mutePacket]

        case "i":
            if parameter != "?" {
                guard let number = Int(parameter), (1...model.inputs.count).contains(number) else {
                    return [Self.errorPacket]
                }
                input = number
            }
            return [inputPacket]

        case "r":
            switch parameter {
            case "~": resetTimer = nil
            case "?": break
            default:
                guard let minutes = Int(parameter), HegelLimits.resetTimerMinutes.contains(minutes) else {
                    return [Self.errorPacket]
                }
                // Observed on an H190: "-r.0" is acknowledged, leaves connections open, and
                // afterwards the timer reads as stopped.
                if minutes == 0 {
                    resetTimer = nil
                    return ["-r.0"]
                }
                resetTimer = minutes
            }
            return ["-r.\(resetTimer.map(String.init) ?? "~")"]

        default:
            return [Self.errorPacket]
        }
    }

    /// Someone turns the front-panel knob. Returns the status the amp then sends out.
    public mutating func turnKnob(by steps: Int) -> [String] {
        volume = min(max(volume + steps, 0), 100)
        return [volumePacket]
    }

    private var powerPacket: String { "-p.\(power ? 1 : 0)" }
    private var volumePacket: String { "-v.\(volume)" }
    private var mutePacket: String { "-m.\(muted ? 1 : 0)" }
    private var inputPacket: String { "-i.\(input)" }
}
