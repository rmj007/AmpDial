// Amplifier models that speak Hegel IP Control, and their input numbering.

import Foundation

public enum HegelModel: String, CaseIterable, Codable, Sendable, Identifiable {
    case h95 = "H95"
    case h120 = "H120"
    case h190 = "H190"
    case h190v = "H190V"
    case h390 = "H390"
    case h590 = "H590"
    case rost = "Röst"

    public var id: String { rawValue }

    /// Input names in input-number order: element 0 is input 1.
    ///
    /// H95, H120, H190, H390 and H590 come from Hegel's IP Control Codes sheet (30.04.2024).
    /// H190V and Röst are not in that sheet; their tables follow Home Assistant's built-in
    /// Hegel integration and are unverified here.
    public var inputs: [String] {
        switch self {
        case .h95:
            return ["Analog 1", "Analog 2", "Coaxial", "Optical 1", "Optical 2", "Optical 3", "USB", "Network"]
        case .h120, .h190:
            return ["Balanced", "Analog 1", "Analog 2", "Coaxial", "Optical 1", "Optical 2", "Optical 3", "USB", "Network"]
        case .h190v:
            return ["XLR", "Analog 1", "Analog 2", "Coaxial", "Optical 1", "Optical 2", "Optical 3", "USB", "Network", "Phono"]
        case .h390:
            return ["XLR", "Analog 1", "Analog 2", "BNC", "Coaxial", "Optical 1", "Optical 2", "Optical 3", "USB", "Network"]
        case .h590:
            return ["XLR 1", "XLR 2", "Analog 1", "Analog 2", "BNC", "Coaxial", "Optical 1", "Optical 2", "Optical 3", "USB", "Network"]
        case .rost:
            return ["Balanced", "Analog 1", "Analog 2", "Coaxial", "Optical 1", "Optical 2", "Optical 3", "USB", "Network"]
        }
    }

    /// Hegel's own name for an input number, or nil when the model has no such input.
    public func inputName(_ number: Int) -> String? {
        inputs.indices.contains(number - 1) ? inputs[number - 1] : nil
    }

    /// Match the model name a device advertises (Bonjour TXT "model=H190"), ignoring case.
    /// Returns nil for Hegel models that do not use IP Control (e.g. H400 streaming amps).
    public init?(advertised: String) {
        let wanted = advertised.trimmingCharacters(in: .whitespaces).uppercased()
        guard let match = Self.allCases.first(where: { $0.rawValue.uppercased() == wanted }) else {
            return nil
        }
        self = match
    }
}

/// Friendly names for amplifiers.
public enum HegelNaming {
    /// A name for display, from the amplifier's network (AirPlay) name.
    ///
    /// Hegel IP Control has no name command; the only name the amp publishes is its network
    /// name. The factory default is the model plus the last six hex digits of the hardware
    /// address, e.g. "H190_A1B2C3": that becomes "Hegel H190". A name the owner has set on the
    /// amp (in its network settings) is shown as it is.
    public static func friendlyName(networkName: String?, model: HegelModel) -> String {
        let fallback = "Hegel \(model.rawValue)"
        guard let name = networkName?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
            return fallback
        }
        return isFactoryName(name) ? fallback : name
    }

    /// True for factory names such as "H190_A1B2C3" (any model prefix, "_", six hex digits).
    public static func isFactoryName(_ name: String) -> Bool {
        let parts = name.split(separator: "_")
        guard parts.count == 2,
              parts[0].uppercased().hasPrefix("H") || parts[0].uppercased().hasPrefix("R"),
              parts[1].count == 6,
              parts[1].allSatisfy(\.isHexDigit)
        else { return false }
        return true
    }
}
