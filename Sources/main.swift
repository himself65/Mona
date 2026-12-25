import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = MonaApp()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
