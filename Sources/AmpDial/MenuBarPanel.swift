// Re-opening the menu-bar panel from code, used by Settings' Done button.

import AppKit

enum MenuBarPanel {
    /// Open the menu-bar panel as if its icon had been clicked.
    ///
    /// SwiftUI's MenuBarExtra has no public "open" call. Its icon is an NSStatusBarButton in a
    /// status-bar window owned by this app, so clicking that button is the reliable way in.
    /// If AppKit ever changes this, nothing happens and the user clicks the icon themselves.
    @MainActor
    static func open() {
        for window in NSApp.windows where window.className.contains("StatusBarWindow") {
            if let button = findStatusButton(in: window.contentView) {
                button.performClick(nil)
                return
            }
        }
    }

    private static func findStatusButton(in view: NSView?) -> NSButton? {
        guard let view else { return nil }
        if let button = view as? NSButton, view.className.contains("StatusBarButton") { return button }
        for subview in view.subviews {
            if let found = findStatusButton(in: subview) { return found }
        }
        return nil
    }
}
