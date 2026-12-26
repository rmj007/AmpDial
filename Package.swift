// swift-tools-version: 6.0
// AmpDial: a macOS menu-bar remote for Hegel amplifiers that use Hegel IP Control
// (H95, H120, H190, H190V, H390, H590, Röst) on TCP port 50001.
import PackageDescription

let package = Package(
    name: "AmpDial",
    platforms: [.macOS(.v15)],
    targets: [
        // Protocol, framing, connection and discovery. No UI, so it can be checked on its own.
        .target(name: "HegelCore"),
        // The menu-bar app itself (SwiftUI). scripts/build-app.sh wraps it into AmpDial.app.
        .executableTarget(name: "AmpDial", dependencies: ["HegelCore"]),
        // Self-checks for HegelCore. The Command Line Tools on this Mac cannot run XCTest or
        // Swift Testing (both need full Xcode), so these run as a plain program:
        //   swift run HegelChecks
        .executableTarget(name: "HegelChecks", dependencies: ["HegelCore"]),
    ]
)
