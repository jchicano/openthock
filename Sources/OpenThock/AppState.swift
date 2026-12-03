import AppKit
import Combine
import OpenThockCore
import OpenThockPacks
import SwiftUI

/// Owns the app's state, menu bar item, event monitor and audio engine.
///
/// Everything runs on the main thread: the event tap source is installed on
/// the main run loop, SwiftUI observes the same object, and audio buffers are
/// pre-rendered so scheduling a hit is cheap enough to do inline.
final class AppState: NSObject, NSApplicationDelegate, ObservableObject {
    private enum DefaultsKey {
        static let enabled = "isEnabled"
        static let pack = "selectedPackID"
        static let volume = "volume"
        static let pitchVariation = "pitchVariation"
        static let playKeyUp = "playKeyUp"
        static let playModifiers = "playModifiers"
        static let expressiveTyping = "expressiveTyping"
        static let spatialAudio = "spatialAudio"
        static let didOnboard = "didOnboard"
        static let statsDay = "statsDay"
        static let statsCount = "statsCount"
    }

    // MARK: - Published settings

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: DefaultsKey.enabled)
            updateStatusAppearance()
            rebuildMenu()
            if isEnabled {
                startMonitoringIfPossible()
            } else {
                monitor.stop()
            }
        }
    }

    @Published var selectedPackID: String {
        didSet {
            defaults.set(selectedPackID, forKey: DefaultsKey.pack)
            updateStatusAppearance()
            rebuildMenu()
        }
    }

    @Published var volume: Double {
        didSet {
            defaults.set(volume, forKey: DefaultsKey.volume)
            audio.setVolume(volume)
        }
    }

    @Published var pitchVariation: Bool {
        didSet { defaults.set(pitchVariation, forKey: DefaultsKey.pitchVariation) }
    }

    @Published var playKeyUp: Bool {
        didSet { defaults.set(playKeyUp, forKey: DefaultsKey.playKeyUp) }
    }

    @Published var playModifiers: Bool {
        didSet { defaults.set(playModifiers, forKey: DefaultsKey.playModifiers) }
    }

    @Published var expressiveTyping: Bool {
        didSet {
            defaults.set(expressiveTyping, forKey: DefaultsKey.expressiveTyping)
            intensity.reset()
            currentTier = .medium
        }
    }

    @Published var spatialAudio: Bool {
        didSet { defaults.set(spatialAudio, forKey: DefaultsKey.spatialAudio) }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            guard !syncingLoginItem else { return }
            do {
                try LoginItem.set(enabled: launchAtLogin)
                loginItemError = nil
            } catch {
                loginItemError = error.localizedDescription
                syncingLoginItem = true
                launchAtLogin = LoginItem.isEnabled
                syncingLoginItem = false
            }
        }
    }

    @Published var loginItemError: String?
    @Published var importError: String?
    @Published private(set) var hasAccessibility = false
    @Published private(set) var keysToday: Int
    @Published private(set) var customPacks: [SoundPack] = [] {
        didSet { rebuildMenu() }
    }

    // MARK: - Services

    let audio = AudioEngine()
    let monitor = KeyMonitor()

    private let defaults = UserDefaults.standard
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var permissionTimer: Timer?
    private var syncingLoginItem = false
    private var statsDay: String
    private var intensity = TypingIntensity()
    private var currentTier: StrikeTier = .medium

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// Copies settings from the pre-rename bundle identifier once, so the
    /// move to OpenThock does not reset the user's configuration.
    private static func migrateLegacyDefaultsIfNeeded() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: DefaultsKey.enabled) == nil,
              let legacy = UserDefaults(suiteName: "com.openkeystroke.app") else {
            return
        }

        let keys = [
            DefaultsKey.enabled, DefaultsKey.pack, DefaultsKey.volume,
            DefaultsKey.pitchVariation, DefaultsKey.playKeyUp,
            DefaultsKey.playModifiers, DefaultsKey.expressiveTyping,
            DefaultsKey.spatialAudio, DefaultsKey.didOnboard,
            DefaultsKey.statsDay, DefaultsKey.statsCount
        ]
        for key in keys {
            guard let value = legacy.object(forKey: key) else { continue }
            defaults.set(value, forKey: key)
        }
    }

    // MARK: - Init

    override init() {
        Self.migrateLegacyDefaultsIfNeeded()

        let defaults = UserDefaults.standard

        isEnabled = defaults.object(forKey: DefaultsKey.enabled) == nil
            ? true
            : defaults.bool(forKey: DefaultsKey.enabled)

        let storedPack = defaults.string(forKey: DefaultsKey.pack) ?? SoundCatalog.defaultID
        let importedPacks = PackLibrary.loadPacks()
        customPacks = importedPacks
        let availableIDs = Set(SoundCatalog.builtInPacks.map(\.id))
            .union(importedPacks.map(\.id))
        selectedPackID = availableIDs.contains(storedPack)
            ? storedPack
            : SoundCatalog.defaultID

        let storedVolume = defaults.object(forKey: DefaultsKey.volume) == nil
            ? 0.7
            : defaults.double(forKey: DefaultsKey.volume)
        volume = min(1, max(0, storedVolume))

        pitchVariation = defaults.object(forKey: DefaultsKey.pitchVariation) == nil
            ? true
            : defaults.bool(forKey: DefaultsKey.pitchVariation)
        playKeyUp = defaults.object(forKey: DefaultsKey.playKeyUp) == nil
            ? true
            : defaults.bool(forKey: DefaultsKey.playKeyUp)
        playModifiers = defaults.bool(forKey: DefaultsKey.playModifiers)
        expressiveTyping = defaults.object(forKey: DefaultsKey.expressiveTyping) == nil
            ? true
            : defaults.bool(forKey: DefaultsKey.expressiveTyping)
        spatialAudio = defaults.object(forKey: DefaultsKey.spatialAudio) == nil
            ? true
            : defaults.bool(forKey: DefaultsKey.spatialAudio)
        launchAtLogin = LoginItem.isEnabled

        let today = Self.currentDayKey()
        if defaults.string(forKey: DefaultsKey.statsDay) == today {
            keysToday = defaults.integer(forKey: DefaultsKey.statsCount)
        } else {
            keysToday = 0
        }
        statsDay = today

        super.init()

        audio.setVolume(volume)
        audio.prepare(currentPack)
        configureMonitor()
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setUpStatusItem()
        refreshPermission()
        if isEnabled {
            startMonitoringIfPossible()
        }
        if !hasAccessibility {
            startPermissionPolling()
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )

        let onboarded = defaults.bool(forKey: DefaultsKey.didOnboard)
        if !onboarded {
            defaults.set(true, forKey: DefaultsKey.didOnboard)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.openSettingsWindow()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        persistStats()
        permissionTimer?.invalidate()
        monitor.stop()
        audio.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        openSettingsWindow()
        return true
    }

    @objc private func appDidBecomeActive() {
        refreshPermission()
    }

    // MARK: - Public state helpers

    var allPacks: [SoundPack] {
        SoundCatalog.builtInPacks + customPacks
    }

    var currentPack: SoundPack {
        allPacks.first { $0.id == selectedPackID } ?? SoundCatalog.defaultSoundPack
    }

    func refreshPermission() {
        let trusted = KeyMonitor.hasAccessibilityPermission
        let changed = trusted != hasAccessibility
        hasAccessibility = trusted

        if trusted {
            stopPermissionPolling()
            startMonitoringIfPossible()
        } else {
            if monitor.isRunning {
                monitor.stop()
            }
            startPermissionPolling()
        }

        if changed {
            rebuildMenu()
        }
    }

    private func startPermissionPolling() {
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) {
            [weak self] _ in
            self?.refreshPermission()
        }
    }

    private func stopPermissionPolling() {
        permissionTimer?.invalidate()
        permissionTimer = nil
    }

    func requestAccessibility() {
        KeyMonitor.requestAccessibilityPermission()
        refreshPermission()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.refreshPermission()
        }
    }

    func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func selectPack(id: String, preview: Bool) {
        guard let pack = allPacks.first(where: { $0.id == id }) else { return }
        selectedPackID = id
        intensity.reset()
        currentTier = .medium
        audio.prepare(pack)
        if preview {
            audio.play(
                pack,
                keyUp: false,
                group: .alpha,
                tier: .medium,
                variation: pitchVariation,
                spatial: spatialAudio,
                preview: true
            )
        }
    }

    func preview(_ pack: SoundPack, keyUp: Bool = false) {
        audio.play(
            pack,
            keyUp: keyUp,
            group: .alpha,
            tier: .medium,
            variation: pitchVariation,
            spatial: spatialAudio,
            preview: true
        )
    }

    // MARK: - Custom packs

    func importPack() {
        let panel = NSOpenPanel()
        panel.title = "Import Sound Pack"
        panel.message = "Choose a folder with down/up audio files, or a single audio file. WAV, AIFF, CAF, M4A and MP3 are supported."
        panel.prompt = "Import"
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let pack = try PackLibrary.importPack(from: url)
            audio.clearCache()
            customPacks = PackLibrary.loadPacks()
            selectPack(id: pack.id, preview: true)
        } catch {
            importError = error.localizedDescription
        }
    }

    func revealPacksFolder() {
        do {
            try PackLibrary.ensureRoot()
        } catch {
            importError = error.localizedDescription
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([PackLibrary.rootURL])
    }

    func deletePack(_ pack: SoundPack) {
        guard pack.isCustom else { return }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Delete “\(pack.name)”?"
        alert.informativeText = "This removes the imported audio files from your Mac."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        do {
            try PackLibrary.delete(pack)
            audio.invalidate(packID: pack.id)
            customPacks = PackLibrary.loadPacks()

            if selectedPackID == pack.id {
                selectedPackID = SoundCatalog.defaultID
                audio.prepare(currentPack)
            }
        } catch {
            importError = error.localizedDescription
        }
    }

    // MARK: - Monitoring

    private func configureMonitor() {
        monitor.onKeyDown = { [weak self] keyCode, isRepeat in
            self?.handleKeyDown(keyCode: keyCode, isRepeat: isRepeat)
        }
        monitor.onKeyUp = { [weak self] keyCode in
            self?.handleKeyUp(keyCode: keyCode)
        }
    }

    private func startMonitoringIfPossible() {
        guard isEnabled, hasAccessibility else { return }
        guard !monitor.isRunning else { return }
        if !monitor.start() {
            NSLog("OpenThock: could not create the keyboard event tap")
        }
    }

    private func handleKeyDown(keyCode: CGKeyCode, isRepeat: Bool) {
        guard isEnabled else { return }
        let group = KeyGroup.forKeyCode(keyCode)

        if KeyMonitor.modifierKeyCodes.contains(keyCode) {
            if playModifiers {
                audio.play(
                    currentPack,
                    keyUp: false,
                    group: .modifier,
                    tier: .medium,
                    variation: pitchVariation,
                    spatial: spatialAudio
                )
            }
            return
        }

        if !isRepeat {
            if expressiveTyping {
                currentTier = intensity.register(
                    timestamp: ProcessInfo.processInfo.systemUptime
                )
            } else {
                currentTier = .medium
            }
            recordKeystroke()
        }

        audio.play(
            currentPack,
            keyUp: false,
            group: group,
            tier: currentTier,
            variation: pitchVariation,
            spatial: spatialAudio
        )
    }

    private func handleKeyUp(keyCode: CGKeyCode) {
        guard isEnabled else { return }
        let group = KeyGroup.forKeyCode(keyCode)

        if KeyMonitor.modifierKeyCodes.contains(keyCode) {
            if playModifiers {
                audio.play(
                    currentPack,
                    keyUp: true,
                    group: .modifier,
                    tier: .medium,
                    variation: pitchVariation,
                    spatial: spatialAudio
                )
            }
            return
        }

        if playKeyUp {
            audio.play(
                currentPack,
                keyUp: true,
                group: group,
                tier: currentTier,
                variation: pitchVariation,
                spatial: spatialAudio
            )
        }
    }

    // MARK: - Stats

    private func recordKeystroke() {
        let today = Self.currentDayKey()
        if today != statsDay {
            statsDay = today
            keysToday = 0
        }
        keysToday += 1
        if keysToday % 25 == 0 {
            persistStats()
        }
    }

    private func persistStats() {
        defaults.set(statsDay, forKey: DefaultsKey.statsDay)
        defaults.set(keysToday, forKey: DefaultsKey.statsCount)
    }

    private static func currentDayKey() -> String {
        dayFormatter.string(from: Date())
    }

    // MARK: - Status item and menu

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "keyboard",
                accessibilityDescription: "OpenThock"
            )
            button.image?.isTemplate = true
            button.toolTip = "OpenThock"
        }
        statusItem = item
        updateStatusAppearance()
        rebuildMenu()
    }

    private func updateStatusAppearance() {
        guard let button = statusItem?.button else { return }
        button.appearsDisabled = !isEnabled
        button.toolTip = isEnabled
            ? "OpenThock — \(currentPack.name)"
            : "OpenThock — Paused"
    }

    private func rebuildMenu() {
        guard let statusItem else { return }

        let menu = NSMenu()

        let header = NSMenuItem(
            title: "OpenThock — \(currentPack.name)",
            action: nil,
            keyEquivalent: ""
        )
        header.isEnabled = false
        menu.addItem(header)

        if !hasAccessibility {
            let warning = NSMenuItem(
                title: "Accessibility permission needed…",
                action: #selector(openSettings),
                keyEquivalent: ""
            )
            warning.target = self
            warning.image = NSImage(
                systemSymbolName: "exclamationmark.triangle",
                accessibilityDescription: nil
            )
            menu.addItem(warning)
        }

        menu.addItem(.separator())

        let enabledItem = NSMenuItem(
            title: "Enabled",
            action: #selector(toggleEnabled),
            keyEquivalent: ""
        )
        enabledItem.target = self
        enabledItem.state = isEnabled ? .on : .off
        menu.addItem(enabledItem)

        let packsItem = NSMenuItem(title: "Sound Pack", action: nil, keyEquivalent: "")
        let packsMenu = NSMenu()
        for pack in SoundCatalog.builtInPacks {
            packsMenu.addItem(packMenuItem(for: pack))
        }
        if !customPacks.isEmpty {
            packsMenu.addItem(.separator())
            let importedHeader = NSMenuItem(
                title: "Imported",
                action: nil,
                keyEquivalent: ""
            )
            importedHeader.isEnabled = false
            packsMenu.addItem(importedHeader)
            for pack in customPacks {
                packsMenu.addItem(packMenuItem(for: pack))
            }
        }
        packsMenu.addItem(.separator())

        let importItem = NSMenuItem(
            title: "Import Sound Pack…",
            action: #selector(importPackFromMenu),
            keyEquivalent: ""
        )
        importItem.target = self
        packsMenu.addItem(importItem)

        let revealItem = NSMenuItem(
            title: "Reveal Packs Folder",
            action: #selector(revealPacksFolderFromMenu),
            keyEquivalent: ""
        )
        revealItem.target = self
        packsMenu.addItem(revealItem)

        packsItem.submenu = packsMenu
        menu.addItem(packsItem)

        let previewItem = NSMenuItem(
            title: "Preview Sound",
            action: #selector(previewCurrentPack),
            keyEquivalent: ""
        )
        previewItem.target = self
        menu.addItem(previewItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(
            title: "About OpenThock",
            action: #selector(openAbout),
            keyEquivalent: ""
        )
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit OpenThock",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    // MARK: - Actions

    private func packMenuItem(for pack: SoundPack) -> NSMenuItem {
        let title = pack.isCustom
            ? "\(pack.name) · \(pack.family.label) (imported)"
            : "\(pack.name) · \(pack.family.label)"
        let item = NSMenuItem(
            title: title,
            action: #selector(selectPackFromMenu(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.representedObject = pack.id
        item.state = pack.id == selectedPackID ? .on : .off
        return item
    }

    @objc private func toggleEnabled() {
        isEnabled.toggle()
    }

    @objc private func selectPackFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        selectPack(id: id, preview: true)
    }

    @objc private func importPackFromMenu() {
        importPack()
    }

    @objc private func revealPacksFolderFromMenu() {
        revealPacksFolder()
    }

    @objc private func previewCurrentPack() {
        preview(currentPack)
    }

    @objc private func openAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let credits = NSAttributedString(
            string: """
            A native, open keyboard sound app for macOS.

            Sounds are synthesized locally in real time. Switch names are used \
            descriptively; all trademarks belong to their respective owners.
            """
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "OpenThock",
            .applicationVersion: "1.1.0",
            .version: "1.1.0",
            .credits: credits
        ])
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc func openSettings() {
        openSettingsWindow()
    }

    func openSettingsWindow() {
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: SettingsView(state: self))
            let window = NSWindow(contentViewController: hosting)
            window.title = "OpenThock"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
