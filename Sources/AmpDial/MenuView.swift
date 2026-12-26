// The panel that drops down from the menu-bar icon.

import AppKit
import HegelCore
import SwiftUI

struct MenuView: View {
    @Environment(AmpController.self) private var amp
    @Environment(AppSettings.self) private var settings
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if amp.isOn {
                volumeSection
                Divider()
                InputGrid()
            } else if amp.isConnected {
                Text("The amplifier is in Eco standby.")
                    .foregroundStyle(.secondary)
                ecoButton
            } else if settings.host.isEmpty && !settings.demoMode {
                Text(amp.discovered.isEmpty
                     ? "Looking for a Hegel amplifier on your network…"
                     : "Choose your amplifier in Settings.")
                    .foregroundStyle(.secondary)
                Button("Try the demo amplifier") { amp.setDemoMode(true) }
                    .help("Control a simulated Hegel H190. No hardware or network needed.")
            } else {
                HStack {
                    Text("Can't reach the amplifier.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Retry") { amp.reconnect() }
                }
            }

            if let error = amp.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack {
                Button("Settings…") {
                    NSApp.activate()
                    openWindow(id: SettingsView.windowID)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    // MARK: Header: name, status, power

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(amp.deviceName).font(.headline)
                Text(amp.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button {
                amp.setPower(!(amp.power ?? false))
            } label: {
                Image(systemName: "power")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(amp.isOn ? Color.green : Color.secondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .disabled(!amp.isConnected)
            .help(amp.isOn ? "Put in standby" : "Turn on")
            .accessibilityLabel(amp.isOn ? "Put amplifier in standby" : "Turn amplifier on")
        }
    }

    // MARK: Volume

    private var volumeSection: some View {
        let volume = amp.volume ?? 0
        // Let the slider reach the current level even if someone turned the knob past the limit,
        // so it shows the truth; moving it still only ever sends levels up to the limit.
        let sliderMax = Double(max(settings.volumeLimit, volume, 1))

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Volume")
                Spacer()
                if amp.muted == true {
                    Text("Muted").font(.caption).foregroundStyle(.orange)
                }
                Text(amp.volume.map(String.init) ?? "–")
                    .monospacedDigit()
                    .frame(minWidth: 28, alignment: .trailing)
            }
            HStack(spacing: 8) {
                Button { amp.nudgeVolume(by: -1) } label: { Image(systemName: "minus") }
                    .buttonStyle(.borderless)

                Slider(
                    value: Binding(
                        get: { Double(volume) },
                        set: { amp.setVolume(Int($0.rounded())) }
                    ),
                    in: 0...sliderMax
                )

                Button { amp.nudgeVolume(by: 1) } label: { Image(systemName: "plus") }
                    .buttonStyle(.borderless)
            }
            Text(amp.volumeAboveLimit
                 ? "Above your limit of \(settings.volumeLimit) (set on the amplifier)."
                 : "Limit \(settings.volumeLimit) · change in Settings")
                .font(.caption2)
                .foregroundStyle(amp.volumeAboveLimit ? .orange : .secondary)
            HStack(spacing: 8) {
                muteButton
                ecoButton
            }
            .padding(.top, 4)
        }
    }

    /// A large tile so it is easy to hit in a hurry; filled orange while muted.
    private var muteButton: some View {
        let isMuted = amp.muted == true
        return Button { amp.toggleMute() } label: {
            Label(isMuted ? "Unmute" : "Mute", systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.callout.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(InputTileStyle(isSelected: isMuted, selectedColor: .orange))
        .help(isMuted ? "Unmute the amplifier" : "Mute the amplifier")
    }

    /// Same job as the ECO button on Hegel's remote: standby, and back on again. Standby keeps the
    /// amp's network connection alive, so the app can wake it. IP Control has a single standby
    /// command, so this and the power button in the header do the same thing.
    private var ecoButton: some View {
        let inStandby = !amp.isOn
        return Button { amp.setPower(inStandby) } label: {
            Label(inStandby ? "Wake from Eco" : "Eco", systemImage: "leaf.fill")
                .font(.callout.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(InputTileStyle(isSelected: inStandby, selectedColor: .green))
        .help(inStandby ? "Turn the amplifier on" : "Put the amplifier in Eco standby")
        .accessibilityLabel(inStandby ? "Wake amplifier from Eco standby" : "Put amplifier in Eco standby")
    }
}
