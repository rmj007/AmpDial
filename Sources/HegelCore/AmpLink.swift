// The app talks to "an amplifier link", not to a socket. Two kinds exist:
//   HegelConnection : TCP to a real amplifier on port 50001
//   SimulatedLink   : an in-process HegelSimulator, for Demo mode
// Both deliver the same HegelMessages through the same callbacks, so the rest of the app cannot
// tell them apart, and Demo mode exercises the same UI and controller code as the real thing.

import Foundation

public typealias AmpLinkState = HegelConnection.State

@MainActor
public protocol AmpLink: AnyObject {
    var state: AmpLinkState { get }
    var onMessage: ((HegelMessage) -> Void)? { get set }
    var onStateChange: ((AmpLinkState) -> Void)? { get set }
    var onLog: ((String) -> Void)? { get set }
    /// Connection reset timer in minutes, or nil for off. See HegelConnection.
    var resetTimerMinutes: Int? { get set }

    func start()
    func stop()
    func restart()
    func send(_ command: HegelCommand)
    func sendReplacingQueuedVolume(_ command: HegelCommand)
    func refreshStatus()
}

extension HegelConnection: AmpLink {}

/// Demo mode: an amplifier that lives inside the app. No network is used.
@MainActor
public final class SimulatedLink: AmpLink {
    /// Delays that make the demo feel like a real network device.
    static let connectDelay: Duration = .milliseconds(300)
    static let replyDelay: Duration = .milliseconds(30)

    public private(set) var state: AmpLinkState = .stopped {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public var onMessage: ((HegelMessage) -> Void)?
    public var onStateChange: ((AmpLinkState) -> Void)?
    public var onLog: ((String) -> Void)?

    public var resetTimerMinutes: Int? = HegelConnection.defaultResetTimerMinutes {
        didSet { if resetTimerMinutes != oldValue, state == .connected { sendResetTimer() } }
    }

    public private(set) var simulator: HegelSimulator
    private var startTask: Task<Void, Never>?
    /// The most recent reply delivery. Each delivery waits for the one before it, so replies
    /// always arrive in the order the commands were sent (two independent Tasks may not).
    private var lastDelivery: Task<Void, Never>?

    public init(simulator: HegelSimulator = HegelSimulator(model: .h190, power: true, volume: 25, input: 2)) {
        self.simulator = simulator
    }

    public func start() {
        guard state == .stopped else { return }
        state = .connecting
        onLog?("Demo: starting the simulated \(simulator.model.rawValue)")
        startTask = Task { [weak self] in
            try? await Task.sleep(for: Self.connectDelay)
            guard !Task.isCancelled, let self else { return }
            self.state = .connected
            self.sendResetTimer()
            self.refreshStatus()
        }
    }

    public func stop() {
        startTask?.cancel()
        startTask = nil
        state = .stopped
    }

    public func restart() {
        stop()
        start()
    }

    public func send(_ command: HegelCommand) {
        guard state == .connected else { return }
        onLog?("→ \(command.packet)")
        let replies = simulator.respond(to: command.packet)
        let previous = lastDelivery
        lastDelivery = Task { [weak self] in
            await previous?.value
            try? await Task.sleep(for: Self.replyDelay)
            guard let self, self.state == .connected else { return }
            for packet in replies {
                self.onLog?("← \(packet)")
                self.onMessage?(HegelMessage(packet: packet))
            }
        }
    }

    public func sendReplacingQueuedVolume(_ command: HegelCommand) {
        send(command)  // nothing is ever queued here
    }

    private func sendResetTimer() {
        send(resetTimerMinutes.map { .resetTimer(minutes: $0) } ?? .resetTimerStop)
    }

    public func refreshStatus() {
        HegelCommand.fullStatusQueries.forEach(send)
    }
}
