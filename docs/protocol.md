# Hegel IP Control: protocol notes

Primary source: Hegel's *IP Control Codes* sheet for H95, H120, H190, H390, H590
(updated 30.04.2024), from support.hegel.com. Summarised here in our own words.

## Transport

- TCP, port **50001**. Any telnet client can test it.
- Packet: `-<command>.<parameter>` followed by a carriage return (`\r`).
- An invalid packet gets an error reply `-e.<code>`. The codes are not documented.
- `?` as the parameter asks the amp to report that setting's current value.

## Commands

| Command | Parameters | Meaning |
|---|---|---|
| `p` power | `1` / `0` / `t` / `?` | on / standby / toggle / status |
| `i` input | `1`…N / `?` | select input (table below) / status |
| `v` volume | `0`–`100` / `u` / `d` / `?` | set % / up / down / status |
| `m` mute | `1` / `0` / `t` / `?` | mute / unmute / toggle / status |
| `r` reset | `0`–`255` / `~` / `?` | drop this connection in N minutes / stop timer / status |

Hegel recommends sending `-r.3` every 2 minutes, so a controller that disappears without closing
its connection (power cut, sleep, crash) does not leave a dead connection on the amp.

Observed on the H190 (2026-12-12), with the test script and the app both connected:
- `-r.0` was answered `-r.0`, but the amp did **not** close either connection in the next 7
  seconds, and the timer then read `-r.~` (off). So it is no use as a "disconnect now" command;
  the app's Reconnect button closes and reopens its own connection instead.
- There is one timer, shared by all controllers: a change made on one connection is broadcast to
  and reported on the others.
- What happens when a non-zero timer runs out has not been tested.

The sheet says the amp uses the status parameters to report its state to the controller. This
app relies on that for knob and remote changes, and also refreshes every 2 minutes in case a
report is missed.

## Input numbers

| # | H95 | H120 / H190 | H390 | H590 |
|---|---|---|---|---|
| 1 | Analog 1 | Balanced | XLR | XLR 1 |
| 2 | Analog 2 | Analog 1 | Analog 1 | XLR 2 |
| 3 | Coaxial | Analog 2 | Analog 2 | Analog 1 |
| 4 | Optical 1 | Coaxial | BNC | Analog 2 |
| 5 | Optical 2 | Optical 1 | Coaxial | BNC |
| 6 | Optical 3 | Optical 2 | Optical 1 | Coaxial |
| 7 | USB | Optical 3 | Optical 2 | Optical 1 |
| 8 | Network | USB | Optical 3 | Optical 2 |
| 9 | | Network | USB | Optical 3 |
| 10 | | | Network | USB |
| 11 | | | | Network |

H190V and Röst are not on the sheet. Their tables in `HegelModel.swift` follow Home Assistant's
built-in Hegel integration and have not been verified. (Home Assistant also lists an "Analog 3"
on the H590; Hegel's sheet does not, and this app follows Hegel.)

## Observed on an H190 (2026-12-10)

Read-only status queries:

| Sent | Reply |
|---|---|
| `-p.?` | `-p.0` (standby, and still answering) |
| `-v.?` | `-v.30` |
| `-m.?` | `-m.0` |
| `-i.?` | `-i.2` (Analog 1) |
| `-r.?` | `-r.~` (no reset timer set) |
| `-x.?` (invalid) | `-e.2` |

- With queries sent back-to-back, an extra `-m.0` arrived and the later replies were shifted by
  one. With the queries paced about a second apart, every reply matched its query. So the app
  sends commands about 80 ms apart and treats replies as a stream: each packet updates whatever
  it names, and is never paired with the request that was sent.
- Bonjour: the amp advertises `_airplay._tcp` and `_raop._tcp` as `H190_A1B2C3` (TXT
  `manufacturer=Hegel`, `model=H190`), and `_spotify-connect._tcp`. It does not advertise port
  50001; discovery uses the AirPlay record.
- Port 80 serves the network module's setup page (device name, DHCP/static IP), not a control API.
  The amp was on DHCP at the time.

## Live control test on the H190 (2026-12-10)

Run from a second TCP connection while AmpDial was connected. The amp was returned to its
starting state afterwards (standby, volume 30, unmuted, Analog 1).

| Sent | Reply | Notes |
|---|---|---|
| `-p.1` | `-p.1`, then `-v.20`, `-v.20`, `-m.0`, `-v.30`, `-i.2` | Woke from standby. During start-up the amp reports volume 20 for a moment, then the real level (30). |
| `-v.28` | `-v.28` | |
| `-v.u` / `-v.d` | `-v.29` / `-v.28` | Up and down move one step (1 %). |
| `-v.30` | `-v.30` | |
| `-m.1` / `-m.t` | `-m.1` / `-m.0` | Toggle works. |
| `-i.9` | `-i.9` | Network input. |
| `-i.2` | `-i.2` | |
| `-p.t` | `-p.0` | Toggle from on puts it in standby. |

**The amp broadcasts every status packet to every connected controller.** AmpDial, on its
own connection, received each change above as it happened, including the replies to queries it
did not send. So:

- the app stays in sync with any other controller (a second Mac, Home Assistant, a phone app);
- request/reply pairing would go wrong whenever another controller is active, which is why the app
  never pairs replies with requests. This may also explain the shifted replies seen in the first
  probe.

Confirmed on the H190 (2026-12-10): turning the front volume knob updates AmpDial's slider
live, so the amp pushes status for front-panel changes too. The IR remote has not been tried
separately but most likely behaves the same.

## Is that every command? (sweep, 2026-12-10)

Every letter a–z and A–Z was sent as a status query (`-<letter>.?`, read-only) to the H190.
Only `p`, `i`, `v`, `m` and `r` answered with a value; every other letter returned `-e.2`.
So the five commands in Hegel's sheet are the complete IP Control set on this firmware.
(The sweep only asked for status, so a command that accepts settings but has no `?` form would not
show up. Hegel documents none.)

How the app covers each command:

| Command | In the app |
|---|---|
| `p` 1, 0, ? | Power button and Eco button (the same command; there is no separate Eco one) |
| `v` 0-100, ? | Slider and ± buttons |
| `m` 1, 0, ? | Mute button |
| `i` 1..N, ? | Input tiles |
| `r` 0-255, ~, ? | Settings › Connection: Off, 3, 5, 10, 30 or 60 minutes |
| `p.t`, `m.t`, `v.u`, `v.d` | Not sent, on purpose. The buttons do the same job with exact values, so a press based on a stale state cannot do the opposite, and the volume limit always applies. |

Everything else the H190 does is outside IP Control:
- **IR remote**: Hegel's remote has the same core functions (power, volume, mute, input). A Mac
  cannot send IR without extra hardware.
- **Streaming (AirPlay, Spotify Connect, UPnP/DLNA)**: these play audio *to* the amp. Playback is
  controlled from the source app, not through the amp.
- **Front-panel menu**: settings such as home-theater bypass, display dimming and the volume
  limit are set on the amp itself and are not reachable over the network.
- **Web page on port 80**: network setup only (device name, DHCP or static IP).
