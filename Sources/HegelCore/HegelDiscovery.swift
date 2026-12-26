// Finds IP-control Hegel amplifiers on the local network.
//
// The H190 does not advertise its control port, but it does advertise AirPlay
// (_airplay._tcp) with TXT keys such as  manufacturer=Hegel  model=H190.
// So: browse AirPlay, keep devices whose manufacturer is Hegel and whose model is one that
// speaks IP Control, then resolve the chosen one to an IPv4 address for port 50001.
//
// Browsing and resolving need macOS "Local Network" permission; the first run shows a prompt.

import Foundation
import Network

public struct DiscoveredAmp: Identifiable, Hashable, Sendable {
    /// The Bonjour service name, e.g. "H190_A1B2C3". Stable across IP address changes.
    public let serviceName: String
    public let model: HegelModel
    public var id: String { serviceName }
}

@MainActor
public final class HegelDiscovery {
    public static let serviceType = "_airplay._tcp"

    /// Called with the full current list whenever it changes.
    public var onChange: (([DiscoveredAmp]) -> Void)?
    /// Called when browsing fails (most often: Local Network permission denied).
    public var onError: ((String) -> Void)?

    public private(set) var amps: [DiscoveredAmp] = []
    private var browser: NWBrowser?
    private var endpoints: [String: NWEndpoint] = [:]

    public init() {}

    public func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: Self.serviceType, domain: "local."), using: .tcp)
        self.browser = browser

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.update(results) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed(let error):
                    self?.onError?("Network discovery failed: \(error.localizedDescription)")
                case .waiting(let error):
                    self?.onError?("Network discovery is waiting: \(error.localizedDescription). "
                        + "Check System Settings › Privacy & Security › Local Network.")
                default:
                    break
                }
            }
        }
        browser.start(queue: .main)
    }

    public func stop() {
        browser?.cancel()
        browser = nil
    }

    private func update(_ results: Set<NWBrowser.Result>) {
        var found: [DiscoveredAmp] = []
        var foundEndpoints: [String: NWEndpoint] = [:]
        for result in results {
            guard case .service(let name, _, _, _) = result.endpoint,
                  case .bonjour(let txt) = result.metadata,
                  txt["manufacturer"]?.caseInsensitiveCompare("Hegel") == .orderedSame,
                  let advertised = txt["model"],
                  let model = HegelModel(advertised: advertised)
            else { continue }
            found.append(DiscoveredAmp(serviceName: name, model: model))
            foundEndpoints[name] = result.endpoint
        }
        found.sort { $0.serviceName < $1.serviceName }
        endpoints = foundEndpoints
        if found != amps {
            amps = found
            onChange?(found)
        }
    }

    /// Resolve a discovered amplifier to an IPv4 address string.
    ///
    /// Bonjour gives a service, not an address. Opening a short TCP connection to the AirPlay
    /// service makes the system resolve it; the connected path then tells us the address,
    /// and the connection is closed straight away. IPv4 is required so the address is a
    /// plain one that also works when typed into Settings.
    public func resolveAddress(of amp: DiscoveredAmp, timeout: Duration = .seconds(6)) async throws -> String {
        guard let endpoint = endpoints[amp.serviceName] else {
            throw DiscoveryError.notVisible(amp.serviceName)
        }
        let parameters = NWParameters.tcp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connection = NWConnection(to: endpoint, using: parameters)
        defer { connection.cancel() }

        return try await withCheckedThrowingContinuation { continuation in
            // The state handler and the timeout race; ResumeOnce makes sure only the first wins.
            let once = ResumeOnce(continuation)

            connection.stateUpdateHandler = { state in
                MainActor.assumeIsolated {
                    switch state {
                    case .ready:
                        if case .hostPort(let host, _)? = connection.currentPath?.remoteEndpoint {
                            once.finish(.success(Self.addressString(host)))
                        } else {
                            once.finish(.failure(DiscoveryError.noAddress(amp.serviceName)))
                        }
                    case .failed(let error), .waiting(let error):
                        once.finish(.failure(DiscoveryError.resolveFailed(amp.serviceName, error.localizedDescription)))
                    default:
                        break
                    }
                }
            }
            connection.start(queue: .main)

            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                once.finish(.failure(DiscoveryError.resolveFailed(amp.serviceName, "timed out")))
            }
        }
    }

    private static func addressString(_ host: NWEndpoint.Host) -> String {
        switch host {
        case .ipv4(let address):
            // Build the dotted form from the raw bytes. The description of an IPv4Address
            // can carry an interface suffix ("192.168.1.50%en0"), which then fails as a host.
            return address.rawValue.map(String.init).joined(separator: ".")
        case .ipv6(let address):
            return "\(address)"
        case .name(let name, _):
            return name
        @unknown default:
            return "\(host)"
        }
    }
}

public enum DiscoveryError: LocalizedError {
    case notVisible(String)
    case noAddress(String)
    case resolveFailed(String, String)

    public var errorDescription: String? {
        switch self {
        case .notVisible(let name):
            return "\(name) is not currently visible on the network."
        case .noAddress(let name):
            return "\(name) was found but reported no IPv4 address."
        case .resolveFailed(let name, let reason):
            return "Could not look up the address of \(name): \(reason)."
        }
    }
}

/// Resumes a continuation at most once; later calls are ignored.
@MainActor
private final class ResumeOnce {
    private var continuation: CheckedContinuation<String, Error>?

    init(_ continuation: CheckedContinuation<String, Error>) {
        self.continuation = continuation
    }

    func finish(_ result: Result<String, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }
}
