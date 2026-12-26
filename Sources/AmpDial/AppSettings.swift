// User preferences, saved in UserDefaults (~/Library/Preferences/io.github.rmj007.AmpDial.plist).

import Foundation
import HegelCore
import Observation

@MainActor
@Observable
final class AppSettings {
    static let defaultVolumeLimit = 60

    private enum Key {
        static let host = "host"
        static let serviceName = "serviceName"
        static let model = "model"
        static let volumeLimit = "volumeLimit"
        static let inputNames = "inputNames"
        static let hiddenInputs = "hiddenInputs"
        static let standbyOnSleep = "standbyOnSleep"
        static let customName = "customName"
        static let demoMode = "demoMode"
        static let resetTimerMinutes = "resetTimerMinutes"
    }

    @ObservationIgnored private let defaults: UserDefaults

    /// IP address or host name of the amplifier. Empty until one is found or entered.
    var host: String { didSet { defaults.set(host, forKey: Key.host) } }

    /// Bonjour name of the chosen amplifier (e.g. "H190_A1B2C3"), when it was picked from
    /// discovery. Used to follow the amp to a new IP address if the router changes it.
    var serviceName: String? { didSet { defaults.set(serviceName, forKey: Key.serviceName) } }

    var model: HegelModel { didSet { defaults.set(model.rawValue, forKey: Key.model) } }

    /// The app never sends a volume above this (percent). The amp's own knob and remote can.
    var volumeLimit: Int { didSet { defaults.set(volumeLimit, forKey: Key.volumeLimit) } }

    /// Custom input names, keyed by input number. Missing or blank means "use Hegel's name".
    var inputNames: [Int: String] {
        didSet {
            let stringKeyed = Dictionary(uniqueKeysWithValues: inputNames.map { (String($0.key), $0.value) })
            defaults.set(stringKeyed, forKey: Key.inputNames)
        }
    }

    /// Input numbers left out of the menu.
    var hiddenInputs: Set<Int> { didSet { defaults.set(Array(hiddenInputs).sorted(), forKey: Key.hiddenInputs) } }

    /// Put the amplifier in standby when this Mac goes to sleep.
    var standbyOnSleep: Bool { didSet { defaults.set(standbyOnSleep, forKey: Key.standbyOnSleep) } }

    /// The owner's own name for the amplifier, e.g. "Living Room". Empty means automatic.
    var customName: String { didSet { defaults.set(customName, forKey: Key.customName) } }

    /// Demo mode: control a simulated H190 inside the app instead of a real amplifier.
    var demoMode: Bool { didSet { defaults.set(demoMode, forKey: Key.demoMode) } }

    /// Choices offered for the connection reset timer. The heartbeat renews it every 2 minutes,
    /// so anything below 3 would run out in between.
    static let resetTimerChoices = [3, 5, 10, 30, 60]

    /// Connection reset timer in minutes; nil is off (stored as 0).
    var resetTimerMinutes: Int? { didSet { defaults.set(resetTimerMinutes ?? 0, forKey: Key.resetTimerMinutes) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        host = Self.withoutInterfaceSuffix(defaults.string(forKey: Key.host) ?? "")
        serviceName = defaults.string(forKey: Key.serviceName)
        model = defaults.string(forKey: Key.model).flatMap(HegelModel.init(rawValue:)) ?? .h190
        let savedLimit = defaults.object(forKey: Key.volumeLimit) as? Int
        volumeLimit = VolumePolicy.clamp(savedLimit ?? Self.defaultVolumeLimit, limit: 100)
        let savedNames = defaults.dictionary(forKey: Key.inputNames) as? [String: String] ?? [:]
        inputNames = Dictionary(uniqueKeysWithValues: savedNames.compactMap { key, value in
            Int(key).map { ($0, value) }
        })
        hiddenInputs = Set(defaults.array(forKey: Key.hiddenInputs) as? [Int] ?? [])
        standbyOnSleep = defaults.bool(forKey: Key.standbyOnSleep)
        customName = defaults.string(forKey: Key.customName) ?? ""
        demoMode = defaults.bool(forKey: Key.demoMode)
        // Missing or unexpected value: Hegel's recommended 3 minutes.
        switch defaults.object(forKey: Key.resetTimerMinutes) as? Int {
        case 0?: resetTimerMinutes = nil
        case let minutes? where Self.resetTimerChoices.contains(minutes): resetTimerMinutes = minutes
        default: resetTimerMinutes = HegelConnection.defaultResetTimerMinutes
        }
    }

    /// "192.168.1.50%en0" -> "192.168.1.50". A pasted address can carry an
    /// interface suffix, which ties the address to one network port (Wi-Fi vs Ethernet).
    static func withoutInterfaceSuffix(_ host: String) -> String {
        guard let percent = host.firstIndex(of: "%") else { return host }
        let address = host[..<percent]
        let isIPv4 = address.split(separator: ".").count == 4 && address.allSatisfy { $0.isNumber || $0 == "." }
        return isIPv4 ? String(address) : host
    }

    /// The name to show for an input: the custom one if set, otherwise Hegel's.
    func displayName(forInput number: Int) -> String {
        if let custom = inputNames[number]?.trimmingCharacters(in: .whitespaces), !custom.isEmpty {
            return custom
        }
        return model.inputName(number) ?? "Input \(number)"
    }

    /// Inputs to list in the menu, in input-number order. The active input is always included,
    /// even if hidden, so the menu never hides what is currently playing.
    func menuInputs(current: Int?) -> [(number: Int, name: String)] {
        model.inputs.indices
            .map { $0 + 1 }
            .filter { !hiddenInputs.contains($0) || $0 == current }
            .map { ($0, displayName(forInput: $0)) }
    }
}
