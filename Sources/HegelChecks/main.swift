// Self-checks for HegelCore. Run with:  swift run HegelChecks
//
// A plain program instead of XCTest / Swift Testing, because those need full Xcode and this
// Mac has only the Command Line Tools. Exits with status 1 if any check fails.

import Foundation
import HegelCore

var failures = 0
var passes = 0

@MainActor func check<T: Equatable>(_ actual: T, _ expected: T, _ label: String, line: Int = #line) {
    if actual == expected {
        passes += 1
    } else {
        failures += 1
        print("FAIL (line \(line)) \(label)\n     expected: \(expected)\n     actual:   \(actual)")
    }
}

// MARK: Parsing amplifier packets
// These are the exact replies an H190 sent during testing (2026-12-10), plus edge cases.

check(HegelMessage(packet: "-p.0"), .power(false), "power standby")
check(HegelMessage(packet: "-p.1\r"), .power(true), "power on, with terminator")
check(HegelMessage(packet: "-v.30"), .volume(30), "volume 30")
check(HegelMessage(packet: "-v.0"), .volume(0), "volume 0")
check(HegelMessage(packet: "-v.100"), .volume(100), "volume 100")
check(HegelMessage(packet: "-v.101"), .unknown("-v.101"), "volume out of range")
check(HegelMessage(packet: "-m.0"), .mute(false), "unmuted")
check(HegelMessage(packet: "-m.1"), .mute(true), "muted")
check(HegelMessage(packet: "-i.2"), .input(2), "input 2")
check(HegelMessage(packet: "-i.0"), .unknown("-i.0"), "input 0 is invalid")
check(HegelMessage(packet: "-r.~"), .resetTimer(nil), "reset timer stopped")
check(HegelMessage(packet: "-r.3"), .resetTimer(3), "reset timer 3 min")
check(HegelMessage(packet: "-e.2"), .error(2), "error reply")
check(HegelMessage(packet: "  -v.45 \n"), .volume(45), "surrounding whitespace")
check(HegelMessage(packet: "-p.x"), .unknown("-p.x"), "bad power flag")
check(HegelMessage(packet: "hello"), .unknown("hello"), "garbage")
check(HegelMessage(packet: "-.1"), .unknown("-.1"), "missing command letter")
check(HegelMessage(packet: ""), .unknown(""), "empty")

// MARK: Encoding commands

check(HegelCommand.power(true).packet, "-p.1", "power on")
check(HegelCommand.power(false).packet, "-p.0", "standby")
check(HegelCommand.powerToggle.packet, "-p.t", "power toggle")
check(HegelCommand.volume(50).packet, "-v.50", "volume 50")
check(HegelCommand.volume(150).packet, "-v.100", "volume clamped high")
check(HegelCommand.volume(-5).packet, "-v.0", "volume clamped low")
check(HegelCommand.volumeUp.packet, "-v.u", "volume up")
check(HegelCommand.volumeDown.packet, "-v.d", "volume down")
check(HegelCommand.mute(true).packet, "-m.1", "mute")
check(HegelCommand.muteToggle.packet, "-m.t", "mute toggle")
check(HegelCommand.input(8).packet, "-i.8", "input 8")
check(HegelCommand.resetTimer(minutes: 3).packet, "-r.3", "reset timer 3")
check(HegelCommand.resetTimer(minutes: 999).packet, "-r.255", "reset timer clamped")
check(HegelCommand.resetTimerStop.packet, "-r.~", "reset timer stop")
check(HegelCommand.volumeQuery.packet, "-v.?", "volume query")
check(Array(HegelCommand.volume(50).wireData), Array("-v.50\r".utf8), "wire bytes end in CR")

// MARK: Framing the byte stream

do {
    var framer = PacketFramer()
    check(framer.append(Data("-v.3".utf8)), [], "partial packet held back")
    check(framer.append(Data("0\r-m.".utf8)), ["-v.30"], "packet completed across reads")
    check(framer.append(Data("0\r-i.2\r".utf8)), ["-m.0", "-i.2"], "two packets in one read")
    check(framer.append(Data("-p.1\r\n".utf8)), ["-p.1"], "CRLF does not create empty packets")
    check(framer.append(Data(repeating: 0x41, count: 300)), [], "oversized garbage")
    check(framer.append(Data("-p.0\r".utf8)), ["-p.0"], "recovers after oversized garbage")
}

// MARK: Models and inputs

check(HegelModel(advertised: "H190"), .h190, "advertised H190")
check(HegelModel(advertised: "h190v"), .h190v, "advertised H190V, case-insensitive")
check(HegelModel(advertised: "H400"), nil, "H400 is a streaming amp, not IP Control")
check(HegelModel.h190.inputs.count, 9, "H190 has 9 inputs")
check(HegelModel.h190.inputName(1), "Balanced", "H190 input 1")
check(HegelModel.h190.inputName(2), "Analog 1", "H190 input 2 (the input the test amp was on)")
check(HegelModel.h190.inputName(8), "USB", "H190 input 8")
check(HegelModel.h190.inputName(9), "Network", "H190 input 9")
check(HegelModel.h190.inputName(10), nil, "H190 has no input 10")
check(HegelModel.h590.inputs.count, 11, "H590 has 11 inputs")

// MARK: Naming

check(HegelNaming.friendlyName(networkName: "H190_A1B2C3", model: .h190), "Hegel H190", "factory name hidden")
check(HegelNaming.friendlyName(networkName: "Living Room", model: .h190), "Living Room", "owner-set name kept")
check(HegelNaming.friendlyName(networkName: nil, model: .h390), "Hegel H390", "no network name")
check(HegelNaming.friendlyName(networkName: "H190V_0A1B2C", model: .h190v), "Hegel H190V", "factory name, H190V")
check(HegelNaming.isFactoryName("H190_D44E1"), false, "five hex digits is not a factory name")
check(HegelNaming.isFactoryName("Hegel"), false, "plain word is not a factory name")

// MARK: Volume safety

check(VolumePolicy.clamp(80, limit: 60), 60, "capped at limit")
check(VolumePolicy.clamp(-3, limit: 60), 0, "never below 0")
check(VolumePolicy.clamp(90, limit: 150), 90, "limit above 100 behaves as 100")
check(VolumePolicy.steps(from: 30, to: 40, limit: 60), [33, 36, 39, 40], "increase ramps")
check(VolumePolicy.steps(from: 30, to: 32, limit: 60), [32], "small increase in one step")
check(VolumePolicy.steps(from: 50, to: 20, limit: 60), [20], "decrease goes straight through")
check(VolumePolicy.steps(from: 30, to: 30, limit: 60), [], "no change, nothing sent")
check(VolumePolicy.steps(from: 55, to: 90, limit: 60), [58, 60], "ramp stops at the limit")
check(VolumePolicy.steps(from: nil, to: 90, limit: 60), [60], "unknown level: clamp only")
check(VolumePolicy.steps(from: 70, to: 75, limit: 60), [60], "already above limit: brought down")

// MARK: Simulator (unit)

do {
    var amp = HegelSimulator(model: .h190, power: false, volume: 30, input: 2)
    check(amp.respond(to: "-p.?"), ["-p.0"], "sim: standby status")
    check(amp.respond(to: "-p.1"), ["-p.1", "-v.30", "-m.0", "-i.2"], "sim: waking reports full state")
    check(amp.respond(to: "-p.1"), ["-p.1"], "sim: already on")
    check(amp.respond(to: "-v.u"), ["-v.31"], "sim: volume up one step")
    check(amp.respond(to: "-v.d"), ["-v.30"], "sim: volume down one step")
    check(amp.respond(to: "-v.101"), ["-e.2"], "sim: volume out of range")
    check(amp.respond(to: "-m.t"), ["-m.1"], "sim: mute toggle")
    check(amp.respond(to: "-i.9"), ["-i.9"], "sim: input 9 (Network)")
    check(amp.respond(to: "-i.10"), ["-e.2"], "sim: H190 has no input 10")
    check(amp.respond(to: "-r.3"), ["-r.3"], "sim: reset timer")
    check(amp.respond(to: "-r.~"), ["-r.~"], "sim: reset timer stopped")
    check(amp.respond(to: "-r.0"), ["-r.0"], "sim: reset timer 0 is acknowledged")
    check(amp.respond(to: "-r.?"), ["-r.~"], "sim: ... and leaves the timer stopped, as on the H190")
    check(amp.respond(to: "-x.?"), ["-e.2"], "sim: unknown command")
    check(amp.respond(to: "garbage"), ["-e.2"], "sim: garbage")
    check(amp.respond(to: "-p.t"), ["-p.0"], "sim: power toggle to standby")
    check(amp.turnKnob(by: -40), ["-v.0"], "sim: knob clamps at 0")
    // Every reply the simulator gives must parse to a known message.
    var unknown = 0
    var probe = HegelSimulator()
    for packet in ["-p.1", "-v.50", "-m.1", "-i.3", "-r.3", "-p.?", "-v.?", "-m.?", "-i.?", "-r.?", "-z.1"] {
        for reply in probe.respond(to: packet) {
            if case .unknown = HegelMessage(packet: reply) { unknown += 1 }
        }
    }
    check(unknown, 0, "sim: every reply parses")
}

// MARK: Integration: the real network code against a simulated amplifier over TCP

/// The latest values each controller has seen.
@MainActor final class Observed {
    var power: Bool?, volume: Int?, muted: Bool?, input: Int?, errors: [Int] = []
    func apply(_ message: HegelMessage) {
        switch message {
        case .power(let on): power = on
        case .volume(let level): volume = level
        case .mute(let on): muted = on
        case .input(let number): input = number
        case .error(let code): errors.append(code)
        case .resetTimer, .unknown: break
        }
    }
}

/// Wait until `condition` holds, or give up after `timeout`.
@MainActor func eventually(_ timeout: Duration = .seconds(3), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

do {
    let server = try SimulatorServer(simulator: HegelSimulator(model: .h190, power: false, volume: 30, input: 2))
    try await server.start()

    let first = HegelConnection(host: "127.0.0.1", port: server.port)
    let seenByFirst = Observed()
    first.onMessage = { seenByFirst.apply($0) }
    first.start()

    check(await eventually { first.state == .connected }, true, "net: connects")
    check(await eventually { seenByFirst.power == false && seenByFirst.volume == 30 && seenByFirst.input == 2 },
          true, "net: initial status arrives")

    first.send(.power(true))
    check(await eventually { seenByFirst.power == true }, true, "net: power on")

    first.send(.volume(40))
    check(await eventually { seenByFirst.volume == 40 }, true, "net: volume set")
    check(server.simulator.volume, 40, "net: amplifier really changed")

    // A second controller sees changes made by the first (the amp broadcasts).
    let second = HegelConnection(host: "127.0.0.1", port: server.port)
    let seenBySecond = Observed()
    second.onMessage = { seenBySecond.apply($0) }
    second.start()
    check(await eventually { second.state == .connected && seenBySecond.volume == 40 }, true, "net: second controller connects")
    first.send(.input(8))
    check(await eventually { seenBySecond.input == 8 }, true, "net: second controller sees first's input change")

    // Mute on and off, seen by both controllers.
    first.send(.mute(true))
    check(await eventually { seenByFirst.muted == true && seenBySecond.muted == true }, true, "net: mute reaches both")
    first.send(.mute(false))
    check(await eventually { seenByFirst.muted == false && seenBySecond.muted == false }, true, "net: unmute reaches both")

    // Connection reset timer: 3 minutes by default, and changes are sent at once.
    check(server.simulator.resetTimer, 3, "net: reset timer defaults to 3 minutes")
    first.resetTimerMinutes = 10
    check(await eventually { server.simulator.resetTimer == 10 }, true, "net: reset timer change is sent")
    first.resetTimerMinutes = nil
    check(await eventually { server.simulator.resetTimer == nil }, true, "net: reset timer off is sent")
    first.resetTimerMinutes = 5

    // Front-panel knob reaches both.
    server.turnKnob(by: 3)
    check(await eventually { seenByFirst.volume == 43 && seenBySecond.volume == 43 }, true, "net: knob change reaches both")

    // Rapid slider drag: only the latest queued level matters, and the amp ends there.
    for level in stride(from: 44, through: 56, by: 2) { first.sendReplacingQueuedVolume(.volume(level)) }
    check(await eventually { server.simulator.volume == 56 && seenByFirst.volume == 56 }, true, "net: drag ends on last level")

    // Invalid command is reported, connection survives.
    first.send(.input(12))
    check(await eventually { seenByFirst.errors.contains(2) }, true, "net: invalid input reported as error 2")
    check(first.state, .connected, "net: still connected after an error")

    // Connection dropped (amp reboot, network glitch): the client reconnects by itself.
    second.stop()
    server.dropAllClients()
    check(await eventually(.seconds(2)) { if case .waitingToRetry = first.state { true } else { false } }, true,
          "net: notices the dropped connection")
    check(await eventually(.seconds(6)) { first.state == .connected }, true, "net: reconnects on its own")
    check(await eventually { server.simulator.resetTimer == 5 }, true, "net: chosen reset timer kept after reconnecting")
    first.send(.mute(true))
    check(await eventually { server.simulator.muted }, true, "net: works after reconnecting")

    // Nothing listening: fails cleanly instead of hanging.
    first.stop()
    server.stop()
    let orphan = HegelConnection(host: "127.0.0.1", port: server.port)
    orphan.start()
    check(await eventually(.seconds(10)) { if case .waitingToRetry = orphan.state { true } else { false } }, true,
          "net: unreachable amp reported, no hang")
    orphan.stop()
} catch {
    check("\(error)", "no error", "net: simulator server starts")
}

// MARK: Demo mode link

do {
    let demo = SimulatedLink(simulator: HegelSimulator(model: .h190, power: false, volume: 20))
    let seen = Observed()
    demo.onMessage = { seen.apply($0) }
    demo.start()
    check(await eventually { demo.state == .connected && seen.volume == 20 && seen.power == false }, true, "demo: starts and reports status")
    demo.send(.power(true))
    demo.send(.volume(33))
    check(await eventually { seen.power == true && seen.volume == 33 }, true, "demo: controls work")
    demo.send(.mute(true))
    check(await eventually { seen.muted == true }, true, "demo: mute works")
    demo.resetTimerMinutes = 30
    check(demo.simulator.resetTimer, 30, "demo: reset timer works")
    demo.stop()
    check(demo.state, .stopped, "demo: stops")
}

print(failures == 0 ? "All \(passes) checks passed." : "\(failures) of \(passes + failures) checks FAILED.")
exit(failures == 0 ? 0 : 1)
