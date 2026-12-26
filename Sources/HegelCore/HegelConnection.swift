// One persistent TCP connection to an amplifier on port 50001.
//
// What it takes care of:
// - Framing: incoming bytes become parsed HegelMessages (see PacketFramer).
// - Pacing: commands are sent one at a time with a short gap. When queries were sent
//   back-to-back during testing on an H190, the amp slipped in an extra packet and the replies
//   arrived shifted; paced one by one they came back clean. Replies are therefore never paired
//   with requests: every packet simply updates the state it names.
// - Heartbeat: "-r.3" every 2 minutes (Hegel's recommendation) plus a status refresh, so a
//   connection left behind by a sleeping or crashed Mac is dropped by the amp after 3 minutes.
// - Reconnect: after any failure it retries with backoff (1 s, 2 s, 4 s ... 30 s).
//
// Everything runs on the main actor; the Network framework calls back on the main queue.

import Foundation
import Network

@MainActor
public final class HegelConnection {
    public static let defaultPort: UInt16 = 50001

    public enum State: Equatable, Sendable {
        case stopped
        case connecting
        case connected
        /// Not connected; a retry is scheduled. `reason` is shown to the user.
        case waitingToRetry(reason: String)
    }

    // Tunables. Kept here, named, rather than buried in the code below.
    static let sendGap: Duration = .milliseconds(80)
    static let connectTimeout: Duration = .seconds(8)
    static let heartbeatInterval: Duration = .seconds(120)
    static let maxBackoff: Duration = .seconds(30)
    /// Upper bound on queued commands; the oldest is dropped beyond it.
    static let maxQueuedCommands = 32

    public let host: String
    public let port: UInt16

    public private(set) var state: State = .stopped {
        didSet { if state != oldValue { onStateChange?(state) } }
    }

    /// Called for every packet received.
    public var onMessage: ((HegelMessage) -> Void)?
    /// Called whenever `state` changes.
    public var onStateChange: ((State) -> Void)?
    /// Diagnostic log lines (sent and received packets, failures).
    public var onLog: ((String) -> Void)?

    /// Minutes after which the amp drops a silent controller, or nil for "never".
    /// Hegel recommends 3, renewed every 2 minutes by the heartbeat, so values below 3 would
    /// expire between heartbeats. Changes are sent to the amp at once.
    public var resetTimerMinutes: Int? = defaultResetTimerMinutes {
        didSet { if resetTimerMinutes != oldValue, state == .connected { sendResetTimer() } }
    }
    public nonisolated static let defaultResetTimerMinutes = 3

    private var connection: NWConnection?
    private var framer = PacketFramer()
    private var queue: [HegelCommand] = []
    private var senderTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var connectTimeoutTask: Task<Void, Never>?
    private var backoff: Duration = .seconds(1)

    public init(host: String, port: UInt16 = HegelConnection.defaultPort) {
        self.host = host
        self.port = port
    }

    // MARK: Public API

    /// Connect, and keep reconnecting until `stop()` is called.
    public func start() {
        guard state == .stopped else { return }
        open()
    }

    /// Close the connection and stop retrying.
    public func stop() {
        tearDown()
        retryTask?.cancel()
        retryTask = nil
        state = .stopped
    }

    /// Drop the current connection and connect again at once (e.g. after the Mac wakes).
    public func restart() {
        guard state != .stopped else { return }
        tearDown()
        retryTask?.cancel()
        retryTask = nil
        backoff = .seconds(1)
        open()
    }

    /// Queue a command. Commands sent while disconnected are discarded: replaying old
    /// volume or power changes minutes later would surprise whoever is in the room.
    public func send(_ command: HegelCommand) {
        guard state == .connected else {
            log("Not connected, dropped \(command.packet)")
            return
        }
        if queue.count >= Self.maxQueuedCommands { queue.removeFirst() }
        queue.append(command)
        startSenderIfNeeded()
    }

    /// Replace any queued-but-unsent volume commands with this one. Used while a slider is
    /// dragged, so the amp follows the latest position instead of replaying every one.
    public func sendReplacingQueuedVolume(_ command: HegelCommand) {
        queue.removeAll { if case .volume = $0 { true } else { false } }
        send(command)
    }

    /// Ask for power, volume, mute and input.
    public func refreshStatus() {
        HegelCommand.fullStatusQueries.forEach(send)
    }

    // MARK: Connection lifecycle

    private func open() {
        guard let port = NWEndpoint.Port(rawValue: port) else {
            state = .waitingToRetry(reason: "Invalid port \(self.port)")
            return
        }
        framer.reset()
        state = .connecting
        log("Connecting to \(host):\(port)")

        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        self.connection = connection

        connection.stateUpdateHandler = { [weak self, weak connection] newState in
            MainActor.assumeIsolated {
                guard let self, let connection, connection === self.connection else { return }
                self.handle(newState)
            }
        }
        connection.start(queue: .main)

        // NWConnection can sit in .preparing/.waiting for a long time when the host is down.
        connectTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: Self.connectTimeout)
            guard !Task.isCancelled, let self, self.state == .connecting else { return }
            self.fail("No answer from \(self.host) (is the amplifier powered at the mains?)")
        }
    }

    private func handle(_ newState: NWConnection.State) {
        switch newState {
        case .ready:
            connectTimeoutTask?.cancel()
            backoff = .seconds(1)
            state = .connected
            log("Connected")
            if let connection { receive(on: connection) }
            sendResetTimer()
            refreshStatus()
            startHeartbeat()
        case .waiting(let error):
            // Typically "connection refused" or "network down". Treat as a failure so the
            // user sees why, and retry on our own schedule.
            fail("Waiting for network: \(error.localizedDescription)")
        case .failed(let error):
            fail("Connection failed: \(error.localizedDescription)")
        case .cancelled, .setup, .preparing:
            break
        @unknown default:
            break
        }
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self, weak connection] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, let connection, connection === self.connection else { return }
                if let data, !data.isEmpty {
                    for packet in self.framer.append(data) {
                        self.log("← \(packet)")
                        self.onMessage?(HegelMessage(packet: packet))
                    }
                }
                if let error {
                    self.fail("Connection lost: \(error.localizedDescription)")
                } else if isComplete {
                    self.fail("The amplifier closed the connection")
                } else {
                    self.receive(on: connection)
                }
            }
        }
    }

    /// Close the connection and schedule a retry.
    private func fail(_ reason: String) {
        log(reason)
        tearDown()
        state = .waitingToRetry(reason: reason)

        let delay = backoff
        backoff = min(backoff * 2, Self.maxBackoff)
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, case .waitingToRetry = self.state else { return }
            self.open()
        }
    }

    /// Cancel the socket and every task tied to it. Does not change `state`.
    private func tearDown() {
        connectTimeoutTask?.cancel()
        heartbeatTask?.cancel()
        senderTask?.cancel()
        connectTimeoutTask = nil
        heartbeatTask = nil
        senderTask = nil
        queue.removeAll()
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
    }

    // MARK: Sending

    private func startSenderIfNeeded() {
        guard senderTask == nil else { return }
        senderTask = Task { [weak self] in
            while let self, !Task.isCancelled, !self.queue.isEmpty, let connection = self.connection {
                let command = self.queue.removeFirst()
                self.log("→ \(command.packet)")
                connection.send(content: command.wireData, completion: .contentProcessed { [weak self, weak connection] error in
                    guard let error else { return }
                    MainActor.assumeIsolated {
                        // Ignore errors from a connection that has since been replaced.
                        guard let self, let connection, connection === self.connection else { return }
                        self.fail("Send failed: \(error.localizedDescription)")
                    }
                })
                try? await Task.sleep(for: Self.sendGap)
            }
            // If cancelled, tearDown() already cleared senderTask (and a new sender may exist).
            if !Task.isCancelled { self?.senderTask = nil }
        }
    }

    private func sendResetTimer() {
        send(resetTimerMinutes.map { .resetTimer(minutes: $0) } ?? .resetTimerStop)
    }

    private func startHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.heartbeatInterval)
                guard !Task.isCancelled, let self, self.state == .connected else { return }
                // Renew the timer. When it is off there is nothing to renew, and repeating "off"
                // would keep cancelling the timer of any other controller (the amp has only one).
                if self.resetTimerMinutes != nil { self.sendResetTimer() }
                // A cheap safety net in case a status push from the amp was ever missed.
                self.refreshStatus()
            }
        }
    }

    private func log(_ line: String) {
        onLog?(line)
    }
}
