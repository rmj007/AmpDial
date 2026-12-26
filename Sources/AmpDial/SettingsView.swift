// Settings window: which amplifier, volume limit, input names, behaviour, diagnostics.

import HegelCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    static let windowID = "settings"

    @Environment(AmpController.self) private var amp
    @Environment(AppSettings.self) private var settings

    @Environment(SettingsFormModel.self) private var form
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        @Bindable var settings = settings
        @Bindable var form = form

        VStack(spacing: 0) {
        Form {
            Section("Amplifier") {
                LabeledContent("Status", value: amp.statusText)
                TextField("Name", text: $settings.customName,
                          prompt: Text(HegelNaming.friendlyName(networkName: settings.serviceName, model: settings.model)))

                if !amp.discovered.isEmpty {
                    ForEach(amp.discovered) { found in
                        HStack {
                            Text(HegelNaming.friendlyName(networkName: found.serviceName, model: found.model))
                            Text(found.serviceName).foregroundStyle(.secondary)
                            Spacer()
                            if found.serviceName == settings.serviceName {
                                Label("In use", systemImage: "checkmark").foregroundStyle(.secondary)
                            } else {
                                Button("Use") { Task { await amp.choose(found) } }
                                    .disabled(amp.isResolving)
                            }
                        }
                    }
                } else {
                    Text("No IP-control Hegel amplifier found on the network yet.")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    TextField("IP address", text: $form.hostDraft, prompt: Text("e.g. 192.168.1.50"))
                    Picker("Model", selection: $form.modelDraft) {
                        ForEach(HegelModel.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 90)
                    Button("Connect") { amp.useManual(host: form.hostDraft, model: form.modelDraft) }
                }
                Toggle("Demo amplifier (a simulated H190, no hardware needed)", isOn: Binding(
                    get: { settings.demoMode },
                    set: { amp.setDemoMode($0) }
                ))
                Text("The amplifier is found automatically when it is on the same network. "
                     + "Type an address only if it is not (another VLAN, for example).")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Volume") {
                Stepper(value: $settings.volumeLimit, in: 10...100, step: 5) {
                    LabeledContent("Volume limit", value: "\(settings.volumeLimit)")
                }
                Text("This app never sets the volume above the limit, and raises volume in small steps. "
                     + "The amplifier's own knob and remote are not limited.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Inputs") {
                ForEach(Array(settings.model.inputs.enumerated()), id: \.offset) { index, hegelName in
                    let number = index + 1
                    HStack {
                        Toggle("Show \(hegelName)", isOn: Binding(
                            get: { !settings.hiddenInputs.contains(number) },
                            set: { show in
                                if show { settings.hiddenInputs.remove(number) } else { settings.hiddenInputs.insert(number) }
                            }
                        ))
                        .labelsHidden()
                        Text("\(number). \(hegelName)")
                            .frame(width: 110, alignment: .leading)
                        TextField("Custom name", text: Binding(
                            get: { settings.inputNames[number] ?? "" },
                            set: { settings.inputNames[number] = $0.isEmpty ? nil : $0 }
                        ), prompt: Text(hegelName))
                    }
                }
                Text("Untick inputs you never use. Names are kept in this app only; the amplifier cannot rename inputs.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Connection") {
                Picker("Connection reset timer", selection: Binding(
                    get: { settings.resetTimerMinutes },
                    set: { amp.setResetTimer(minutes: $0) }
                )) {
                    Text("Off").tag(Int?.none)
                    ForEach(AppSettings.resetTimerChoices, id: \.self) { minutes in
                        Text(minutes == HegelConnection.defaultResetTimerMinutes
                             ? "\(minutes) minutes (recommended)" : "\(minutes) minutes").tag(Int?.some(minutes))
                    }
                }
                LabeledContent("Amplifier reports", value: amp.isConnected ? (amp.resetTimerReport ?? "–") : "–")
                HStack {
                    Text("Close and reopen the connection")
                    Spacer()
                    Button("Reconnect") { amp.reconnect() }
                        .disabled(settings.host.isEmpty && !settings.demoMode)
                }
                Text("Hegel's safeguard against stuck control connections, such as one left behind by a sleeping Mac: "
                     + "it runs out only if it is not renewed. The app renews it every 2 minutes. "
                     + "It is not a sleep timer: it never turns the amplifier off. All controllers share one timer.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Behaviour") {
                Toggle("Put the amplifier in standby when this Mac sleeps", isOn: $settings.standbyOnSleep)
                Toggle("Open \(Branding.appName) at login", isOn: Binding(
                    get: { form.launchAtLogin },
                    set: { form.setLaunchAtLogin($0) }
                ))
                if let error = form.launchAtLoginError {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            }

            Section {
                Text("\(Branding.appName) \(Branding.version)")
                Text(Branding.disclaimer)
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Diagnostics") {
                DisclosureGroup("Connection log") {
                    ScrollView {
                        Text(amp.log.suffix(150).joined(separator: "\n"))
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 180)
                }
            }
        }
        .formStyle(.grouped)

            // Back to the menu panel. Esc does the same.
            Divider()
            HStack {
                Spacer()
                Button("Done") {
                    dismissWindow(id: Self.windowID)
                    MenuBarPanel.open()
                }
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
            }
            .padding(12)
        }
        .frame(width: 520)
        .frame(minHeight: 560)
        .onAppear {
            form.hostDraft = settings.host
            form.modelDraft = settings.model
            form.refreshLaunchAtLogin()
        }
    }
}

/// State that belongs to the Settings form itself rather than to the saved settings.
/// (An @Observable object instead of @State; see AmpDialApp for why.)
@MainActor
@Observable
final class SettingsFormModel {
    /// Draft of the manual address, so typing does not reconnect on every keystroke.
    var hostDraft = ""
    var modelDraft: HegelModel = .h190
    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    private(set) var launchAtLoginError: String?

    func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enable: Bool) {
        do {
            if enable {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
            launchAtLogin = enable
        } catch {
            launchAtLoginError = "Could not change the login item: \(error.localizedDescription). "
                + "It works only when running the built app."
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
