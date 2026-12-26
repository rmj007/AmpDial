// App name and version, read from the app bundle at run time (set by scripts/build-app.sh).

import Foundation

enum Branding {
    static let appName: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "AmpDial"

    /// "dev" when run outside the .app, e.g. with swift run.
    static let version: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

    static let disclaimer =
        "Unofficial. Not affiliated with or endorsed by Hegel Music Systems AS. Hegel is their trademark."
}
