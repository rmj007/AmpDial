// A TCP server on 127.0.0.1 that behaves like a Hegel amplifier, backed by HegelSimulator.
// Lets HegelChecks run the app's real network code (HegelConnection) end to end.
// It lives in the checks target only: the app itself never listens on the network.

import Foundation
import HegelCore
import Network

@MainActor
final class SimulatorServer {
    private(set) var simulator: HegelSimulator
    private let listener: NWListener
    private var clients: [ObjectIdentifier: (connection: NWConnection, framer: PacketFramer)] = [:]

    var clientCount: Int { clients.count }
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    init(simulator: HegelSimulator) throws {
        self.simulator = simulator
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    /// Start listening; returns once the port is known.
    func start() async throws {
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        listener.start(queue: .main)
        for _ in 0..<100 where port == 0 {
            try await Task.sleep(for: .milliseconds(20))
        }
        guard port != 0 else { throw CocoaError(.featureUnsupported) }
    }

    func stop() {
        dropAllClients()
        listener.cancel()
    }

    /// Close every client connection, as a network glitch or an amp reboot would.
    func dropAllClients() {
        for (_, client) in clients { client.connection.cancel() }
        clients.removeAll()
    }

    /// Simulate the front-panel volume knob.
    func turnKnob(by steps: Int) {
        broadcast(simulator.turnKnob(by: steps))
    }

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        clients[id] = (connection, PacketFramer())
        connection.start(queue: .main)
        receive(on: connection)
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                let id = ObjectIdentifier(connection)
                guard var client = self.clients[id] else { return }
                if let data, !data.isEmpty {
                    let packets = client.framer.append(data)
                    self.clients[id] = client
                    for packet in packets {
                        self.broadcast(self.simulator.respond(to: packet))
                    }
                }
                if isComplete || error != nil {
                    self.clients[id] = nil
                    connection.cancel()
                } else {
                    self.receive(on: connection)
                }
            }
        }
    }

    /// Like the real amplifier: every status packet goes to every connected controller.
    private func broadcast(_ packets: [String]) {
        let bytes = Data(packets.map { $0 + "\r" }.joined().utf8)
        for (_, client) in clients {
            client.connection.send(content: bytes, completion: .contentProcessed { _ in })
        }
    }
}
