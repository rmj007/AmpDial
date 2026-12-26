# Architecture

```
┌────────────────────────── AmpDial (app, SwiftUI) ──────────────────────────┐
│  AmpDialApp ────── MenuBarExtra: MenuView ─ InputGrid                       │
│                  └─ Window: SettingsView (+ SettingsFormModel)              │
│                                                                             │
│  AmpController (@Observable) ─ the app's single source of truth             │
│   • state: power, volume, mute, input, connection, errors, log              │
│   • actions: setPower, setVolume (via VolumePolicy), selectInput, demo …    │
│   • follows the amp to a new IP, sleep/wake handling                        │
│  AppSettings (@Observable, UserDefaults) · Branding · MenuBarPanel          │
└───────────────┬─────────────────────────────────────────────────────────────┘
                │ any AmpLink
┌───────────────▼──────────────── HegelCore (library, no UI) ─────────────────┐
│  AmpLink (protocol)                                                         │
│   ├─ HegelConnection : TCP :50001, pacing, heartbeat, reconnect             │
│   └─ SimulatedLink   : in-process HegelSimulator (Demo mode)                │
│  HegelProtocol  : HegelMessage (parse) / HegelCommand (encode)              │
│  PacketFramer   : byte stream → packets                                     │
│  HegelDiscovery : Bonjour (_airplay._tcp) → DiscoveredAmp → IPv4            │
│  HegelModel     : models, input tables · HegelNaming                        │
│  VolumePolicy   : limit + ramp rules                                        │
│  HegelSimulator : protocol-accurate software amplifier                      │
└─────────────────────────────────────────────────────────────────────────────┘
         ▲
┌────────┴──────── HegelChecks (executable) ─────────┐
│  unit checks + SimulatorServer (TCP) integration   │
└─────────────────────────────────────────────────────┘
```

## Principles

- **The amplifier is the source of truth.** The app shows what the amp reports. Each incoming
  packet updates the one value it names; replies are never paired with requests, because the amp
  sends every status packet to every connected controller (verified on an H190).
- **One seam for the outside world.** Everything that talks to an amplifier goes through
  `AmpLink`. The real TCP link and the simulator share it, so Demo mode and the integration checks
  run the same controller and UI code as real use.
- **Pure logic is separate and checked.** Parsing, encoding, framing, naming, input tables and
  volume rules have no I/O and are covered by `HegelChecks`.
- **Safety rules live in one place.** `VolumePolicy` decides every volume level the app sends:
  capped at the limit, ramped upwards, immediate downwards.
- **Main-actor only.** All state and networking callbacks run on the main actor (the Network
  framework delivers on the main queue). No locks, no data races; Swift 6 strict concurrency.
- **Least privilege.** Sandbox with outgoing network only; the app never listens. The TCP
  simulator server exists only in the checks target.

## Data flow: moving the volume slider

1. `MenuView` slider → `AmpController.setVolume(target)`
2. `VolumePolicy.steps(from:to:limit:)` → e.g. `[33, 36, 39, 40]`
3. Each step: optimistic UI update, then `AmpLink.sendReplacingQueuedVolume(.volume(n))`
4. `HegelConnection` queues it, sends `-v.n\r` 80 ms after the previous packet
5. The amp replies `-v.n` to every controller → `PacketFramer` → `HegelMessage.volume(n)` →
   `AmpController` (echoes within 600 ms of our own send are ignored so the slider doesn't jump)

## Files

| Area | File |
|---|---|
| App entry, scenes | `Sources/AmpDial/AmpDialApp.swift` |
| State and actions | `Sources/AmpDial/AmpController.swift` |
| Settings storage | `Sources/AmpDial/AppSettings.swift` |
| Menu panel, input tiles | `MenuView.swift`, `InputGrid.swift` |
| Settings window | `SettingsView.swift`, `MenuBarPanel.swift` |
| Protocol, framing | `Sources/HegelCore/HegelProtocol.swift`, `PacketFramer.swift` |
| Links | `HegelConnection.swift`, `AmpLink.swift` (SimulatedLink) |
| Discovery, models | `HegelDiscovery.swift`, `HegelModel.swift` |
| Simulator | `HegelSimulator.swift` |
| Checks | `Sources/HegelChecks/` |
| Packaging | `scripts/build-app.sh`, `scripts/make-icon.swift`, `scripts/make-dmg.sh`, `packaging/` |
