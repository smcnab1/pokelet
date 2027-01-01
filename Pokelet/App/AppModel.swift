import AppKit
import Combine
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    @Published var settingsPage = SettingsPage.pointer
    @Published private(set) var prefs: Preferences
    @Published private(set) var mode = InteractionMode()
    @Published private(set) var loginStatus: SMAppService.Status = .notRegistered
    @Published private(set) var shortcutMessage: String?
    @Published private(set) var presentationMessage: String?
    @Published private(set) var audioMessage: String?
    @Published private(set) var generalMessage: String?
    @Published private(set) var pointerMessage: String?
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var inputMonitoringGranted = false
    @Published private(set) var needsInputMonitoring = false

    let analytics: UsageAnalytics
    let isAcceptanceProfile: Bool
    let isStudioAcceptance: Bool
    let presentationAvailable: Bool
    var isMenuBarExit: ((CGPoint) -> Bool)? {
        didSet { tap.isMenuBarExit = isMenuBarExit }
    }

    @Published private(set) var clickSoundAccessibility = false

    private let store: PreferenceStore
    private let cursor = CursorController()
    private let tap = PresentationTap()
    private let sound: SoundPlayer
    private let interactiveClickSound = InteractiveClickSound()
    struct InputStartup {
        var accessibility = { PresentationTap.accessibilityGranted }
        var startCursor: (CursorController) -> Bool = { $0.start() }
        var startTap: (PresentationTap, Bool) -> PresentationTap.StartResult = { $0.start(shortcutReady: $1) }
    }

    private let input: InputStartup
    private let keys: HotKeys
    private var presentationShortcuts: PresentationShortcuts?
    private var suspended = false
    private var audioNeedsRecovery = false

    init(preferences: UserDefaults? = nil, keys: HotKeys = HotKeys(), input: InputStartup = InputStartup()) {
        self.keys = keys
        self.input = input
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let acceptance = arguments.contains("--acceptance-profile")
        var defaults = acceptance ? UserDefaults(suiteName: "uk.co.sammcnab.Pokelet.Acceptance")! : .standard
        var supportDirectory = acceptance ? "Pokelet Acceptance" : "Pokelet"
        let updateAcceptance = Bundle.main.bundleIdentifier == UpdateService.acceptanceBundleID
        isStudioAcceptance = updateAcceptance || arguments.contains("--studio-acceptance") ||
            Bundle.main.bundleIdentifier == "uk.co.sammcnab.Pokelet.StudioAcceptance"
        presentationAvailable = !isStudioAcceptance && acceptance && arguments.contains("--presentation-acceptance")
        if isStudioAcceptance {
            defaults = UserDefaults(suiteName: "uk.co.sammcnab.Pokelet.StudioAcceptance.Preferences")!
            supportDirectory = "Pokelet Studio Acceptance"
        }
        if updateAcceptance {
            defaults = .standard
            supportDirectory = "Pokelet Update Acceptance"
        }
        isAcceptanceProfile = isStudioAcceptance || acceptance
        #else
        let defaults = UserDefaults.standard
        #if POKELET_UPDATE_ACCEPTANCE
        let supportDirectory = "Pokelet Update Acceptance"
        presentationAvailable = false
        #else
        presentationAvailable = true
        let supportDirectory = "Pokelet"
        #endif
        isStudioAcceptance = false
        isAcceptanceProfile = false
        #endif
        analytics = UsageAnalytics(configuration: Self.analyticsConfiguration(), defaults: preferences ?? defaults)
        let store = PreferenceStore(defaults: preferences ?? defaults)
        self.store = store
        prefs = store.load()
        sound = SoundPlayer(supportDirectory: supportDirectory)
    }

    private static func analyticsConfiguration() -> UsageAnalytics.Configuration? {
        #if DEBUG || POKELET_UPDATE_ACCEPTANCE
        return nil
        #else
        let process = ProcessInfo.processInfo
        let bundle = Bundle.main
        guard bundle.bundleIdentifier == "uk.co.sammcnab.Pokelet",
              process.environment["CI"] == nil,
              process.environment["XCTestConfigurationFilePath"] == nil,
              process.environment["XCTestBundlePath"] == nil,
              process.environment["XCODE_RUNNING_FOR_PREVIEWS"] == nil,
              !process.arguments.contains(where: {
                  $0.hasPrefix("--acceptance-") || $0.hasSuffix("-acceptance")
              }) else { return nil }

        return UsageAnalytics.Configuration(
            appID: bundle.object(forInfoDictionaryKey: "PokeletTelemetryDeckAppID") as? String,
            namespace: bundle.object(forInfoDictionaryKey: "PokeletTelemetryDeckNamespace") as? String,
            version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        )
        #endif
    }

    func start() {
        keys.onFire = { [weak self] action in
            guard let self else { return }
            switch action {
            case .pointer: self.togglePointer()
            case .presentation, .presentationAlternate: self.endPresentation(nil)
            }
        }
        cursor.onClick = { [weak self] point, target in self?.handleClickSound(at: point, target: target) }
        cursor.onTrackingFailure = { [weak self] in self?.trackingFailed() }
        tap.onClick = { [weak self] point, secondary in self?.cursor.tap(at: point, secondary: secondary) }
        tap.onStop = { [weak self] reason in self?.endPresentation(reason) }
        registerPointerShortcut()
        refreshClickSoundAccessibility()
        refreshLoginStatus()
        mode.setPointer(!isStudioAcceptance && prefs.restoreEnabled && prefs.lastEnabled)
        applyInputState()
    }

    func shutDown() {
        interactiveClickSound.cancel()
        tap.invalidate()
        cursor.stop()
        presentationShortcuts = nil
        keys.stop()
        sound.stopPreview()
        sound.stop()
    }

    func togglePointer() {
        guard !isStudioAcceptance else { return }
        pointerMessage = nil
        if mode.presentation { endPresentation(nil) }
        let enabled = !mode.pointer
        mode.setPointer(enabled)
        update(\.lastEnabled, enabled)
        applyInputState()
    }

    func startPresentation() {
        guard !mode.presentation, !suspended, presentationAvailable else { return }
        presentationMessage = nil
        needsInputMonitoring = false
        refreshPermissionStatus()
        guard accessibilityGranted else {
            presentationMessage = "Grant Accessibility access in Presentation settings, then try again."
            return
        }
        beginPresentation()
        applyInputState()
        refreshPermissionStatus()
    }

    private func beginPresentation() {
        guard let shortcuts = PresentationShortcuts(alternate: prefs.presentationShortcut,
                                                    register: keys.register, unregister: keys.unregister) else {
            presentationMessage = "⌃⌥T is unavailable. Free that shortcut before starting Presentation Mode."
            return
        }
        // Never arm a tap unless we can first show the character.
        cursor.apply(prefs, presentation: true)
        guard input.startCursor(cursor) else {
            presentationMessage = "Presentation Mode needs a working onscreen pointer."
            return
        }
        if !mode.showsPointer { prepareClickSound() }
        let result = input.startTap(tap, keys.contains(.presentation))
        _ = mode.startPresentation(tapReady: result == .ready)
        switch result {
        case .ready:
            guard mode.presentation else { return }
            presentationShortcuts = shortcuts
            if shortcuts.alternateUnavailable {
                presentationMessage = "Alternate shortcut unavailable. Use Escape or ⌃⌥T to restore clicks."
            }
        case .accessibilityRequired:
            presentationMessage = "Grant Accessibility access in Presentation settings, then try again."
        case .inputMonitoringRequired:
            needsInputMonitoring = true
            presentationMessage = "macOS could not observe Escape. Grant Input Monitoring in Presentation settings."
        case .mouseButtonsHeld:
            presentationMessage = "Release all mouse buttons and try again."
        case .unavailable:
            presentationMessage = "The input tap or Escape shortcut is unavailable. Try again outside secure text entry."
        }
    }

    func refreshPermissionStatus() {
        guard presentationAvailable else { return }
        accessibilityGranted = input.accessibility()
        inputMonitoringGranted = PresentationTap.inputMonitoringGranted
    }

    func requestAccessibility() {
        guard presentationAvailable else { return }
        tap.requestAccessibility()
        refreshPermissionStatus()
    }

    func requestInputMonitoring() {
        guard presentationAvailable, needsInputMonitoring else { return }
        tap.requestInputMonitoring()
        refreshPermissionStatus()
    }

    func endPresentation(_ reason: String?) {
        guard mode.presentation else { return }
        tap.stop()
        presentationShortcuts = nil
        mode.stopPresentation()
        presentationMessage = reason
        applyInputState()
    }

    func pause() {
        suspended = true
        interactiveClickSound.cancel()
        tap.invalidate()
        if mode.presentation { endPresentation("Presentation Mode ended when the session became inactive.") }
        cursor.stop()
        sound.stop()
        sound.stopPreview()
    }

    func resume() {
        guard suspended else { return }
        suspended = false
        keys.clearPressedKeys()
        applyInputState()
    }

    func screensChanged() { cursor.rebuildScreens() }
    func spaceChanged() { cursor.spaceChanged() }
    func setReplacementWindow(_ window: NSWindow?) {
        cursor.replacementWindow = window
        cursor.refreshPlacement()
    }
    func keyWindowChanged() { cursor.refreshPlacement() }
    func menuTrackingChanged(started: Bool) { cursor.menuTrackingChanged(started: started) }
    func motionPreferenceChanged() { cursor.cancelAnimations() }
    func appBecameActive() {
        refreshClickSoundAccessibility()
        cursor.activationChanged(isActive: true)
        refreshLoginStatus()
        refreshPermissionStatus()
    }
    func appWillResignActive() { cursor.activationChanged(isActive: false) }

    func update<T>(_ key: WritableKeyPath<Preferences, T>, _ value: T) {
        var next = prefs
        next[keyPath: key] = value
        setPreferences(next)
    }

    private func setPreferences(_ next: Preferences) {
        let soundChanged = next.sound != prefs.sound || next.soundEnabled != prefs.soundEnabled ||
            (next.volume == 0) != (prefs.volume == 0)
        guard next != prefs else { return }
        if next.soundTrigger != prefs.soundTrigger || soundChanged { interactiveClickSound.cancel() }
        prefs = next
        store.save(next)
        cursor.apply(next, presentation: mode.presentation)
        if soundChanged {
            sound.stopPreview()
            prepareClickSound()
        }
    }

    func setShortcut(_ shortcut: Shortcut, presentation: Bool) {
        guard !presentation || (presentationAvailable && !mode.presentation) else { return }
        let other = presentation ? prefs.pointerShortcut : prefs.presentationShortcut
        guard shortcut.isAssignable else {
            shortcutMessage = "Use a key with Control, Option or Command."
            return
        }
        guard shortcut != other, presentation || shortcut != .presentationDefault else {
            shortcutMessage = "That shortcut is already assigned in Pokelet."
            return
        }
        if isStudioAcceptance {
            shortcutMessage = nil
            update(\.pointerShortcut, shortcut)
            return
        }
        if presentation {
            // Check availability without claiming a global shortcut while idle.
            let action: HotKeys.Action = shortcut == .presentationDefault ? .presentation : .presentationAlternate
            guard keys.register(shortcut, for: action) else {
                shortcutMessage = "That shortcut is in use or reserved by macOS."
                return
            }
            keys.unregister(action)
        } else if !keys.register(shortcut, for: .pointer) {
            shortcutMessage = "That shortcut is in use or reserved by macOS."
            return
        }
        shortcutMessage = nil
        update(presentation ? \.presentationShortcut : \.pointerShortcut, shortcut)
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        guard !isStudioAcceptance else { return }
        generalMessage = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            generalMessage = error.localizedDescription
        }
        refreshLoginStatus()
    }

    func chooseCustomSound() {
        let panel = NSOpenPanel()
        panel.title = "Choose a click sound"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        let completion: (NSApplication.ModalResponse) -> Void = { [weak self, weak panel] response in
            guard response == .OK, let self, let url = panel?.url else { return }
            do {
                try self.sound.importSound(from: url)
                var next = self.prefs
                next.customSoundName = url.lastPathComponent
                next.sound = .custom
                let reimporting = self.prefs.sound == .custom
                self.setPreferences(next)
                if reimporting {
                    self.sound.stopPreview()
                    self.prepareClickSound()
                }
            } catch { self.audioMessage = error.localizedDescription }
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: completion) }
        else { panel.begin(completionHandler: completion) }
    }

    func previewSound() {
        audioMessage = nil
        guard prefs.sound != .silent, prefs.volume > 0 else { return }
        do { try sound.preview(prefs.sound, volume: prefs.volume) }
        catch { audioMessage = error.localizedDescription }
    }

    func reset() {
        analytics.setEnabled(false)
        interactiveClickSound.cancel()
        endPresentation(nil)
        mode.setPointer(false)
        cursor.stop()
        sound.stop()
        sound.stopPreview()
        store.reset()
        prefs = Preferences()
        keys.stop()
        registerPointerShortcut()
        audioMessage = nil
        presentationMessage = nil
        pointerMessage = nil
        generalMessage = nil
        if loginStatus == .enabled || loginStatus == .requiresApproval { toggleLaunchAtLogin(false) }
        do { try sound.removeCustomSound() } catch { audioMessage = error.localizedDescription }
    }

    private func refreshLoginStatus() {
        guard !isStudioAcceptance else { return }
        loginStatus = SMAppService.mainApp.status
    }

    private func registerPointerShortcut() {
        guard !isStudioAcceptance else { return }
        shortcutMessage = keys.register(prefs.pointerShortcut, for: .pointer)
            ? nil : "Unavailable shortcut: \(prefs.pointerShortcut.title)"
    }

    private var shouldPlayClickSound: Bool {
        prefs.soundEnabled && prefs.volume > 0 && prefs.sound != .silent
    }

    private func prepareClickSound() {
        audioMessage = nil
        audioNeedsRecovery = false
        guard cursor.isRunning, shouldPlayClickSound else { sound.stop(); return }
        do { try sound.prepare(prefs.sound) }
        catch {
            audioMessage = error.localizedDescription
            audioNeedsRecovery = true
        }
    }

    func refreshClickSoundAccessibility() {
        clickSoundAccessibility = InteractiveClickSound.accessibilityGranted
    }

    private func handleClickSound(at point: CGPoint, target: pid_t?) {
        guard shouldPlayClickSound else { return }
        switch prefs.soundTrigger.playback(accessibility: clickSoundAccessibility, presentation: mode.presentation) {
        case .play: playClickSound()
        case .silent: return
        case .classify:
            interactiveClickSound.classify(at: point, target: target) { [weak self] actionable in
                guard let self, self.cursor.isRunning, !self.suspended, !self.mode.presentation, actionable else { return }
                self.playClickSound()
            }
        }
    }

    private func playClickSound() {
        guard shouldPlayClickSound else { return }
        if sound.play(volume: prefs.volume) { audioNeedsRecovery = false; return }
        guard !audioNeedsRecovery else { return }
        // Recreate the pool once if playback fails after an output change.
        prepareClickSound()
        if !sound.play(volume: prefs.volume) {
            audioNeedsRecovery = true
            if audioMessage == nil {
                audioMessage = "macOS could not play this sound. Re-enable click sounds to retry."
            }
        }
    }

    private func applyInputState() {
        cursor.apply(prefs, presentation: mode.presentation)
        guard !suspended, mode.showsPointer else {
            interactiveClickSound.cancel()
            cursor.stop()
            sound.stop()
            return
        }
        let wasRunning = cursor.isRunning
        if input.startCursor(cursor) {
            if !wasRunning { prepareClickSound() }
        } else if mode.showsPointer {
            trackingFailed()
        }
    }

    func trackingFailed() {
        interactiveClickSound.cancel()
        tap.invalidate()
        presentationShortcuts = nil
        sound.stop()
        mode.setPointer(false)
        update(\.lastEnabled, false)
        pointerMessage = "Pokelet could not start the overlay. The macOS cursor is available."
    }
}
