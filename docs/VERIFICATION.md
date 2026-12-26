# Verification and validation

Three layers: automated checks (every change), live hardware tests (protocol and network
changes), and a manual UI script (before every release).

## 1. Automated checks: `swift run HegelChecks`

110 checks, all passing on 2026-12-12 (run 3 times in a row to rule out flakiness).

| Group | What it proves |
|---|---|
| Parsing (18) | Every real H190 reply parses; out-of-range, malformed and empty packets are rejected safely |
| Encoding (16) | Every documented command encodes exactly; out-of-range values are clamped |
| Framing (6) | Packets split across reads, several per read, CRLF, oversized garbage and recovery |
| Models (10) | Input tables match Hegel's sheet; advertised model names map correctly; H400 rejected |
| Naming (6) | Factory names ("H190_A1B2C3") become "Hegel H190"; owner-set names are kept |
| Volume safety (10) | Limit, ramp steps, immediate decreases, unknown current level, already above limit |
| Simulator (18) | The software amp answers exactly as the real H190 did |
| Network integration (21) | Real `HegelConnection` against the simulator over TCP: connects, status, power, volume, mute, reset timer, broadcast to a second controller, knob changes, slider-drag coalescing, error handling, reconnect after a dropped connection, clean failure when nothing is listening |
| Demo mode (5) | The in-app simulator link starts, controls, mute and reset timer work, stops |

Limits: the checks cover `HegelCore`. The SwiftUI layer is covered by the manual script below
until Xcode UI tests exist (they need full Xcode).

## 2. Live hardware tests (Hegel H190, firmware as of 2026-12-10)

| Test | Result |
|---|---|
| Discovery via Bonjour (also inside the App Sandbox) | ✅ found `H190_A1B2C3` |
| Status queries p/v/m/i/r | ✅ |
| Power on / standby / toggle | ✅ |
| Volume set, up, down | ✅ |
| Mute on, toggle | ✅ |
| Input select | ✅ |
| Status broadcast to all controllers | ✅ |
| Front-knob change shown in the app | ✅ |
| `-r.0` acknowledged; connections stay open; timer then off (2026-12-12) | ✅ |
| Command sweep: no undocumented commands | ✅ only p, i, v, m, r answer |
| Sandboxed, hardened build connects and controls | ✅ |

Details in [protocol.md](protocol.md).

## 3. Manual UI script (run before each release, in Demo mode and with real hardware)

1. First launch: Local Network prompt appears; after Allow, the amp is found and the panel shows
   its name ("Hegel H190", not "H190_A1B2C3").
2. Deny Local Network → panel offers Demo mode; Demo mode works.
3. Power button: on ↔ standby; panel switches between controls and "in Eco standby".
   Eco button: same, and reads "Wake from Eco" in standby.
4. Volume: drag slider; ± buttons; click far right on the track → rises in small steps, stops at
   the limit; turn the amp's knob → slider follows.
5. Mute button toggles: orange "Unmute" while muted, and the "Muted" label appears. Muting from the
   Hegel remote changes the button too.
6. Input tiles: each switches input; the selected tile is highlighted; hidden inputs don't appear
   (except the active one).
7. Settings: rename amplifier, rename an input, hide an input, change the volume limit; all are
   reflected in the panel; **Done** and Esc close Settings and reopen the panel.
8. Unplug the amp's network cable (or block it) → panel shows the problem and retries; plug back
   in → reconnects by itself.
9. Sleep the Mac with "standby on sleep" on → amp goes to standby; wake → app reconnects.
10. Open at login: toggle on, log out and in → app starts.
11. Light and dark mode: tiles and text readable in both.
12. Settings › Connection: change the reset timer → "Amplifier reports" follows; Reconnect
    reconnects within a few seconds.
13. VoiceOver: every control is announced with a meaningful label.
