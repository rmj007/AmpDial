// The app's view of the amplifier: current state, plus the actions the UI can take.
//
// State comes only from what the amplifier reports (or, for volume while dragging, from what
// we just sent). Every incoming packet updates the one value it names; replies are never
// matched to requests (see HegelConnection for why).

import AppKit
import Foundation
import HegelCore
import Observation
import os

@MainActor
@Observable
final class AmpController {
    let settings: AppSettings

    private(set) var connectionState: HegelConnection.State = .stopped
    private(set) var power: Bool?
    private(set) var volume: Int?
    private(set) var muted: Bool?
    private(set) var input: Int?
    /// The connection reset timer as the amp last reported it ("3 minutes", "Off"), nil if unknown.
    private(set) var resetTimerReport: String?
    /// Last problem worth showing in the menu (rejected command, discovery trouble).
    private(set) var lastError: String?
    private(set) var discovered: [DiscoveredAmp] = []
    /// True while looking up a discovered amp's address.
    private(set) var isResolving = false
    /// Recent protocol traffic and events, newest last, for Settings › Diagnostics.
    private(set) var log: [String] = []

    /// A real amplifier (HegelConnection) or the Demo-mode simulator (SimulatedLink).
    @ObservationIgnored private var connection: (any AmpLink)?
    @ObservationIgnored private let discovery = HegelDiscovery()
    @ObservationIgnored private var rampTask: Task<Void, Never>?
    /// When the app last sent a volume level. The amp's echo of an older level can arrive
    /// while the slider is still moving; echoes in this window are ignored so the slider
    /// does not jump backwards. The 2-minute status refresh corrects any drift.
    @ObservationIgnored private var lastVolumeSend: ContinuousClock.Instant?
    @ObservationIgnored private var sleepObservers: [NSObjectProtocol] = []

    private static let echoWindow: Duration = .milliseconds(600)
    private static let rampInterval: Duration = .milliseconds(90)  // a bit above the send gap
    private static let maxLogLines = 300

    init(settings: AppSettings) {
        self.settings = settings

        discovery.onChange = { [weak self] amps in self?.discoveryChanged(amps) }
        discovery.onError = { [weak self] message in
            self?.lastError = message
            self?.appendLog(message)
        }
        discovery.start()

        observeSleepAndWake()
        if settings.demoMode || !settings.host.isEmpty { openConnection() }
    }

    // MARK: Derived state for the UI

    var isConnected: Bool { connectionState == .connected }
    var isOn: Bool { isConnected && power == true }
    var volumeAboveLimit: Bool { (volume ?? 0) > settings.volumeLimit }

    /// Your own name if set, else the amp's network name unless it is the factory one
    /// ("H190_A1B2C3"), else "Hegel H190".
    var deviceName: String {
        if settings.demoMode { return "Demo \(settings.model == .h190 ? "Hegel H190" : "amplifier")" }
        let custom = settings.customName.trimmingCharacters(in: .whitespaces)
        if !custom.isEmpty { return custom }
        return HegelNaming.friendlyName(networkName: settings.serviceName, model: settings.model)
    }

    var statusText: String {
        switch connectionState {
        case .stopped:
            return settings.host.isEmpty ? "No amplifier chosen yet" : "Not connected"
        case .connecting:
            return settings.demoMode ? "Starting the demo…" : "Connecting to \(settings.host)…"
        case .waitingToRetry(let reason):
            return reason
        case .connected:
            switch power {
            case true?: return "On · \(input.map(settings.displayName(forInput:)) ?? "…")"
            case false?: return "Standby"
            case nil: return "Connected"
            }
        }
    }

    // MARK: Actions

    func setPower(_ on: Bool) {
        lastError = nil
        connection?.send(.power(on))
        if on {
            // The amp takes a few seconds to come out of standby; ask again once it has.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                self?.connection?.refreshStatus()
            }
        }
    }

    /// Move the volume towards `target`, capped at the user's limit and ramped when rising.
    func setVolume(_ target: Int) {
        guard let connection, isConnected else { return }
        lastError = nil
        rampTask?.cancel()
        let levels = VolumePolicy.steps(from: volume, to: target, limit: settings.volumeLimit)
        guard !levels.isEmpty else { return }

        rampTask = Task { [weak self] in
            for (index, level) in levels.enumerated() {
                guard !Task.isCancelled, let self else { return }
                self.volume = level  // optimistic: show it at once
                self.lastVolumeSend = .now
                connection.sendReplacingQueuedVolume(.volume(level))
                if index < levels.count - 1 {
                    try? await Task.sleep(for: Self.rampInterval)
                }
            }
        }
    }

    func nudgeVolume(by delta: Int) {
        guard let volume else { return }
        setVolume(volume + delta)
    }

    func setMute(_ on: Bool) {
        lastError = nil
        connection?.send(.mute(on))
    }

    func toggleMute() {
        setMute(!(muted ?? false))
    }

    /// Change the amp's connection reset timer; nil switches it off.
    func setResetTimer(minutes: Int?) {
        settings.resetTimerMinutes = minutes
        connection?.resetTimerMinutes = minutes
    }

    func selectInput(_ number: Int) {
        lastError = nil
        connection?.send(.input(number))
    }

    /// Use an amplifier found on the network: look up its address, save it, connect.
    func choose(_ amp: DiscoveredAmp) async {
        isResolving = true
        defer { isResolving = false }
        do {
            let address = try await discovery.resolveAddress(of: amp)
            settings.serviceName = amp.serviceName
            settings.model = amp.model
            use(host: address)
        } catch {
            lastError = error.localizedDescription
            appendLog(error.localizedDescription)
        }
    }

    /// Use an address typed by hand.
    func useManual(host: String, model: HegelModel) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastError = "Enter the amplifier's IP address, e.g. 192.168.1.50."
            return
        }
        settings.serviceName = nil  // a typed address is not tied to a Bonjour name
        settings.model = model
        use(host: trimmed)
    }

    /// Switch Demo mode (a simulated H190 inside the app) on or off.
    func setDemoMode(_ on: Bool) {
        lastError = nil
        settings.demoMode = on
        if on {
            settings.model = .h190  // the simulator is an H190
            openConnection()
        } else if !settings.host.isEmpty {
            openConnection()
        } else {
            connection?.stop()
            connection = nil
            connectionState = .stopped
            power = nil; volume = nil; muted = nil; input = nil; resetTimerReport = nil
        }
    }

    func reconnect() {
        if connection == nil { openConnection() } else { connection?.restart() }
    }

    // MARK: Connection

    private func use(host: String) {
        lastError = nil
        settings.demoMode = false  // choosing a real amplifier ends the demo
        settings.host = host
        openConnection()
    }

    private func openConnection() {
        connection?.stop()
        power = nil; volume = nil; muted = nil; input = nil; resetTimerReport = nil

        let connection: any AmpLink = settings.demoMode ? SimulatedLink() : HegelConnection(host: settings.host)
        connection.resetTimerMinutes = settings.resetTimerMinutes
        connection.onMessage = { [weak self] message in self?.handle(message) }
        connection.onStateChange = { [weak self] state in self?.connectionStateChanged(state) }
        connection.onLog = { [weak self] line in self?.appendLog(line) }
        self.connection = connection
        connection.start()
    }

    private func connectionStateChanged(_ state: HegelConnection.State) {
        connectionState = state
        if case .waitingToRetry = state {
            followAmpToNewAddressIfNeeded()
        }
    }

    private func handle(_ message: HegelMessage) {
        switch message {
        case .power(let on):
            power = on
        case .volume(let level):
            if let sent = lastVolumeSend, ContinuousClock.now - sent < Self.echoWindow {
                break  // an echo of a level we sent moments ago; the slider already shows ours
            }
            volume = level
        case .mute(let on):
            muted = on
        case .input(let number):
            input = number
        case .resetTimer(let minutes):
            // Our own heartbeat being acknowledged, or another controller changing the timer.
            resetTimerReport = minutes.map { $0 == 0 ? "Off" : "\($0) minutes" } ?? "Off"
        case .error(let code):
            lastError = "The amplifier rejected a command (error \(code))."
        case .unknown(let packet):
            appendLog("Ignored unrecognised packet: \(packet)")
        }
    }

    // MARK: Discovery

    private func discoveryChanged(_ amps: [DiscoveredAmp]) {
        discovered = amps
        appendLog(amps.isEmpty ? "Discovery: no amplifier visible"
                  : "Discovery: found " + amps.map { "\($0.serviceName) (\($0.model.rawValue))" }.joined(separator: ", "))
        // First run: nothing configured and exactly one candidate, so pick it.
        if settings.host.isEmpty, !settings.demoMode, amps.count == 1, let only = amps.first {
            appendLog("Found \(only.serviceName) (\(only.model.rawValue)); connecting")
            Task { await choose(only) }
        } else {
            followAmpToNewAddressIfNeeded()
        }
    }

    /// If the saved amp is visible on the network but we cannot reach it at the saved
    /// address, its IP has probably changed (DHCP). Look it up again and switch.
    private func followAmpToNewAddressIfNeeded() {
        guard case .waitingToRetry = connectionState,
              !settings.demoMode,
              !isResolving,
              let name = settings.serviceName,
              let amp = discovered.first(where: { $0.serviceName == name })
        else { return }

        Task {
            isResolving = true
            defer { isResolving = false }
            guard let address = try? await discovery.resolveAddress(of: amp),
                  address != settings.host else { return }
            appendLog("\(name) moved from \(settings.host) to \(address)")
            use(host: address)
        }
    }

    // MARK: Sleep and wake

    private func observeSleepAndWake() {
        let center = NSWorkspace.shared.notificationCenter
        sleepObservers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.settings.standbyOnSleep, self.power == true else { return }
                self.appendLog("Mac going to sleep: putting the amplifier in standby")
                self.connection?.send(.power(false))
            }
        })
        sleepObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                // The socket rarely survives sleep; start fresh.
                self?.appendLog("Mac woke: reconnecting")
                self?.reconnect()
            }
        })
    }

    // MARK: Log

    /// Also written to the system log, readable with:
    ///   log show --last 5m --predicate 'subsystem == "io.github.rmj007.AmpDial"'
    @ObservationIgnored private let systemLog = Logger(subsystem: "io.github.rmj007.AmpDial", category: "amp")

    private func appendLog(_ line: String) {
        systemLog.info("\(line, privacy: .public)")
        let stamp = Date.now.formatted(date: .omitted, time: .standard)
        log.append("\(stamp)  \(line)")
        if log.count > Self.maxLogLines { log.removeFirst(log.count - Self.maxLogLines) }
    }
}
