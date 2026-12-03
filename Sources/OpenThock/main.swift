import AppKit

// Accessory app: no Dock icon, no main window. The status item and the
// settings window are created by AppState once the app finishes launching.
let app = NSApplication.shared
let appState = AppState()
app.delegate = appState
app.setActivationPolicy(.accessory)
app.run()
