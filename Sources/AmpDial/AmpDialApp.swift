// App entry point: a menu-bar item plus a Settings window. No Dock icon (LSUIElement in
// the bundle's Info.plist, written by scripts/build-app.sh).

import HegelCore
import SwiftUI

@main
struct AmpDialApp: App {
    // Plain stored properties rather than @State: in this SDK @State is a compiler macro whose
    // plugin ships only with full Xcode, and this project builds with the Command Line Tools.
    // SwiftUI creates the App value once, and these are @Observable, so views still update.
    private let settings: AppSettings
    private let amp: AmpController
    private let settingsForm = SettingsFormModel()

    init() {
        let settings = AppSettings()
        self.settings = settings
        self.amp = AmpController(settings: settings)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environment(amp)
                .environment(settings)
        } label: {
            // Filled speaker while the amp is on; outline in standby or when unreachable.
            Image(systemName: amp.isOn ? "hifispeaker.fill" : "hifispeaker")
                .accessibilityLabel(Branding.appName)
        }
        .menuBarExtraStyle(.window)

        Window("\(Branding.appName) Settings", id: SettingsView.windowID) {
            SettingsView()
                .environment(amp)
                .environment(settings)
                .environment(settingsForm)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
    }
}
