# AmpDial

An **unofficial** Mac menu-bar remote for Hegel amplifiers: power, volume, mute and inputs, over
your local network. No cloud, no account.

> AmpDial is an independent hobby project. It is not affiliated with, endorsed by or supported by
> Hegel Music Systems AS. "Hegel" is their trademark, used here only to say which amplifiers the
> app works with.

<img src="docs/panel.png" width="300" alt="The AmpDial panel in Demo mode: power, volume, mute, Eco and input tiles">

## Compatibility

| Amplifier | Status |
|---|---|
| H190 | Tested on real hardware |
| H95, H120, H390, H590 | Untested; built from Hegel's published IP Control sheet |
| H190V, Röst | Untested; input names are unconfirmed |
| H150, H200, H400, H600 | Not supported (they use a different control system) |

If you try an untested model, start at a low volume, and please report how it went.

## What it does

- **Power**: on and standby. The amp listens in standby, so it can be woken from the Mac.
  It cannot be woken if it is switched off at the mains.
- **Eco**: the same as the ECO button on Hegel's remote. It puts the amp in standby and becomes
  **Wake from Eco**. (The power button in the corner does the same.)
- **Mute**: a large button that turns orange while muted.
- **Volume**: slider and ± buttons, with two safety rules:
  - a **volume limit** (default 60) the app never goes above;
  - **ramped increases**: a big jump up is sent as small steps, while turning down is immediate.

  The amp's own knob and remote are not limited.
- **Input** selection from a grid of tiles with connector icons, with your own names for inputs
  and the option to hide unused ones.
- **Live state**: changes made on the amp itself or by another controller show up in the menu at
  once (the amp sends status to every connected controller; confirmed with the front knob on an
  H190), plus a status refresh every 2 minutes as a safety net.
- **Finds the amp by itself** through its AirPlay (Bonjour) advertisement, and follows it to a new
  IP address if the router changes it. A typed address works too.
- **Standby when the Mac sleeps** (optional) and **open at login** (optional).
- **Demo mode**: a simulated H190 inside the app, for trying it without hardware.
- **Friendly name**: shows "Hegel H190" rather than the network ID, or a name you choose.
- **Private by design**: sandboxed, outgoing local-network connections only, no data collected.
- **Connection** settings: the amp's connection reset timer (3 minutes by default, as Hegel
  recommends) and a Reconnect button.
- A connection log under Settings › Diagnostics.

What IP Control cannot do on these models: track info, play/pause, stream format, balance,
display brightness, home-theater bypass. The amp's AirPlay, Spotify Connect and UPnP endpoints
are ways to send it audio, not ways to control it.

## Install

1. Download `AmpDial-<version>.dmg` from this repository's **Releases** page and drag AmpDial onto
   Applications. It needs macOS 15 or later on an Apple silicon Mac.
2. Open it. macOS will say it cannot check the app, because it is not notarized by Apple (that
   needs a paid developer membership). If you trust it, go to System Settings › Privacy &
   Security and click **Open Anyway**. Building from source avoids this.
3. Click **Allow** when asked about finding devices on your local network. A speaker icon appears
   in the menu bar; there is no Dock icon.

No amplifier at hand? Choose **Try the demo amplifier** in the panel.

## Build and run

Needs macOS 15 or later and the Xcode Command Line Tools (full Xcode not required).

```bash
scripts/build-app.sh            # builds "build/AmpDial.app"
scripts/build-app.sh --install  # also copies it to ~/Applications
scripts/make-dmg.sh             # builds the installer disk image
open "build/AmpDial.app"
```

On first launch macOS asks whether AmpDial may find devices on your local network.
Choose **Allow**; without it the app can neither find nor reach the amplifier. To change it later:
System Settings › Privacy & Security › Local Network.

Checks for the protocol layer:

```bash
swift run HegelChecks
```

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how the code is organised
- [docs/VERIFICATION.md](docs/VERIFICATION.md): checks, hardware tests, manual test script
- [docs/protocol.md](docs/protocol.md): Hegel IP Control, and what was observed on an H190

## Layout

| Path | What |
|---|---|
| `Sources/HegelCore/HegelProtocol.swift` | Packet parsing and command encoding |
| `Sources/HegelCore/PacketFramer.swift` | Splits the TCP stream into packets |
| `Sources/HegelCore/HegelConnection.swift` | Persistent connection: pacing, heartbeat, reconnect |
| `Sources/HegelCore/HegelDiscovery.swift` | Bonjour discovery and address lookup |
| `Sources/HegelCore/HegelModel.swift` | Models and their input tables |
| `Sources/HegelCore/VolumePolicy.swift` | Volume limit and ramp rules |
| `Sources/AmpDial/` | The SwiftUI menu-bar app |
| `Sources/HegelChecks/main.swift` | Self-checks (`swift run HegelChecks`) |
| `docs/protocol.md` | Protocol notes and what was observed on the H190 |

## Notes for building with the Command Line Tools only

- XCTest and Swift Testing need full Xcode, so the checks are a plain executable target.
- In this SDK SwiftUI's `@State` is a macro whose plugin ships only with Xcode. The app keeps
  state in `@Observable` classes instead (see `AmpDialApp.swift`).
- If full Xcode is installed later, the checks can move to Swift Testing unchanged in substance.

## Privacy and security

AmpDial collects nothing and contacts no server. Its settings stay on your Mac.


Hegel IP Control has no authentication: anything on your network can control the amplifier.
This app only talks to it on your local network.

## License

[MIT](LICENSE): free to use, change and share, with no warranty.
