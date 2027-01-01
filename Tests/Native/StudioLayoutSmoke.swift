import AppKit
import Carbon.HIToolbox
import Sparkle
import SwiftUI

@main
enum StudioLayoutSmoke {
    @MainActor
    static func main() {
        _ = NSApplication.shared
        precondition(Set(ProcessInfo.processInfo.arguments).isSuperset(of: [
            "--acceptance-profile", "--presentation-acceptance", "--studio-acceptance"
        ]))
        checkPresentationShortcuts()
        let releaseModel = AppModel()
        precondition(releaseModel.presentationAvailable && !releaseModel.isAcceptanceProfile && !releaseModel.isStudioAcceptance,
                     "A Release build must ignore Debug acceptance flags")
        precondition(!releaseModel.analytics.isAvailable, "Acceptance profiles must exclude analytics")
        // Never arm a real event tap on a trusted developer machine.
        if !PresentationTap.accessibilityGranted {
            releaseModel.startPresentation()
            precondition(releaseModel.presentationMessage?.contains("Accessibility") == true)
        }
        precondition(!releaseModel.mode.presentation && !releaseModel.mode.pointer)
        print("Release ignored the Debug profiles and offered Presentation Mode without arming it.")
        let comparator = SUStandardVersionComparator.default
        precondition(comparator.compareVersion("10", toVersion: "9") == .orderedDescending)
        precondition(comparator.compareVersion("3", toVersion: "3") == .orderedSame)
        precondition(comparator.compareVersion("2", toVersion: "3") == .orderedAscending)
        precondition(SettingsPage.about.shortcut == 6 && SettingsPage.updates.shortcut == 7)

        let suite = "Pokelet.AnimationLayout." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Missing layout preferences") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let animations = AppModel(preferences: defaults)
        animations.update(\.clickOnly, true)
        animations.update(\.clickDuration, .twoSeconds)
        precondition(PreferenceStore(defaults: defaults).load().clickDuration == .twoSeconds)

        let updates = UpdateService(defaults: nil)
        updates.start()
        precondition(!updates.isAvailable && !updates.canCheck && !updates.automaticallyChecks,
                     "A bundle without an update feed must remain usable with updates disabled.")
        for scheme in [ColorScheme.light, .dark] {
            for larger in [false, true] {
                let pane = size(of: UpdateSettings(updates: updates, presentation: false, showWhatsNew: {}),
                                scheme: scheme, larger: larger, width: 508)
                precondition(pane.width == 508, "Updates overflowed the minimum Studio width.")
                let notes = size(of: WhatsNewView(version: "1.2.0", current: nil, history: [], windowHeight: 440),
                                 scheme: scheme, larger: larger)
                precondition(notes.width <= 508 && notes.height <= 400, "What's New cannot fit in minimum Studio.")
                let window = SettingsView.defaultWindowSize(largerText: larger)
                let pointer = size(of: PointerStudio(model: releaseModel, wide: true, windowHeight: window.height),
                                   scheme: scheme, larger: larger, width: window.width - 102)
                precondition(pointer.height + 74 <= window.height,
                             "Default Studio size must fit the main pane. Pointer content is \(pointer.height).")

                let blackBox = StudioLabel("Project", symbol: "chevron.left.forwardslash.chevron.right")
                let compact = StudioLabel("Project", symbol: "book.closed")
                let website = StudioLabel("Project", symbol: "globe")
                let sizes = [blackBox, compact, website].map {
                    size(of: $0.studioFont(.body), scheme: scheme, larger: larger)
                }
                precondition(sizes.allSatisfy { abs($0.width - sizes[0].width) < 0.1 },
                             "Leading symbols changed the title column")

                let animationPane = size(of: AnimationSettings(model: animations, wide: false),
                                         scheme: scheme, larger: larger, width: 508)
                // ImageRenderer can round a proposed width by a couple of floating-point steps.
                precondition(abs(animationPane.width - 508) <= 2 * CGFloat(508).ulp,
                             "Click-only duration changed compact Studio width to \(animationPane.width).")

                let analytics = size(of: PrivacyAnalyticsSettings(analytics: releaseModel.analytics),
                                     scheme: scheme, larger: larger, width: 508)
                precondition(analytics.width == 508, "Privacy & Analytics overflowed its proposed width.")

                let diagnostics = FeedbackDiagnostics(prefs: Preferences(), presentation: false)
                let about = size(of: AboutSettings(wide: false, diagnostics: diagnostics),
                                 scheme: scheme, larger: larger, width: 508)
                let standard = size(of: AboutSettings(wide: true, diagnostics: diagnostics),
                                    scheme: scheme, larger: larger, width: 834)
                precondition(about.width == 508 && standard.width == 834,
                             "About overflowed its proposed width")
                precondition(about.height > standard.height,
                             "Compact About should stack sections and wrap the longer text")
            }
        }
        let label = StudioLabel("Project on GitHub", symbol: "book.closed").studioFont(.body)
        precondition(size(of: label, scheme: .light, larger: true).width >
                     size(of: label, scheme: .light, larger: false).width,
                     "Larger Studio text did not increase the label size")

        if let display = NSScreen.screens.first {
            let overlay = CursorOverlayWindow(display: display)
            precondition(overlay.ignoresMouseEvents && !overlay.canBecomeKey && !overlay.canBecomeMain)
            precondition(!overlay.isVisible && overlay.contentView?.isFlipped == false)
            overlay.close()
        }
        print("Native Studio layout passed in light and dark, compact and wide, and both text sizes.")
    }

    @MainActor
    private static func checkPresentationShortcuts() {
        let suite = "Pokelet.StudioLayoutSmoke." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferenceStore(defaults: defaults)
        let original = UserDefaults.standard.data(forKey: PreferenceStore.key)
        let alternate = Shortcut(keyCode: UInt32(kVK_ANSI_Y), modifiers: UInt32(controlKey | optionKey))
        var prefs = Preferences()
        prefs.presentationShortcut = alternate
        prefs.lastEnabled = true
        store.save(prefs)

        // Install the real application handler without claiming global shortcuts.
        var held: [UInt32: EventHotKeyID] = [:]
        var pending: [() -> Void] = []
        var unavailable: Shortcut?
        let keys = HotKeys(reserve: { shortcut, id in
            guard shortcut != unavailable, held[shortcut.keyCode] == nil else { return nil }
            held[shortcut.keyCode] = id
            return { held.removeValue(forKey: shortcut.keyCode) }
        }, enqueue: { pending.append($0) })
        var attempts = 0
        var result: PresentationTap.StartResult? = .ready
        let input = AppModel.InputStartup(accessibility: { true }, startCursor: { _ in result != nil },
                                          startTap: { _, ready in
            attempts += 1
            precondition(ready)
            return result!
        })
        let model = AppModel(preferences: defaults, keys: keys, input: input)
        model.start()
        let mandatory = Shortcut.presentationDefault
        func checkReleased() {
            precondition(!model.mode.presentation && held.count == 1 && held[prefs.pointerShortcut.keyCode] != nil)
        }
        func start() {
            model.startPresentation()
            precondition(model.mode.presentation && held.count == 3)
        }

        unavailable = mandatory
        model.startPresentation()
        checkReleased()
        precondition(attempts == 0)
        unavailable = alternate
        model.startPresentation()
        precondition(model.mode.presentation && held.count == 2 && held[mandatory.keyCode] != nil)
        precondition(model.presentationMessage?.contains("Alternate") == true)
        model.endPresentation(nil)
        checkReleased()
        unavailable = nil
        for failure: PresentationTap.StartResult? in [nil, .unavailable, .mouseButtonsHeld,
                                                      .accessibilityRequired, .inputMonitoringRequired] {
            result = failure
            model.startPresentation()
            checkReleased()
        }
        result = .ready
        model.update(\.presentationShortcut, mandatory)
        model.startPresentation()
        precondition(model.mode.presentation && held.count == 2)
        model.endPresentation(nil)
        checkReleased()
        model.update(\.presentationShortcut, alternate)

        start()
        let old = held[mandatory.keyCode]!
        send(old, kEventHotKeyPressed)
        precondition(pending.count == 1)
        model.endPresentation(nil)
        checkReleased()
        start()
        send(old, kEventHotKeyPressed, expected: OSStatus(eventNotHandledErr))
        pending.removeFirst()()
        precondition(pending.isEmpty && model.mode.presentation)
        let current = held[mandatory.keyCode]!
        send(current, kEventHotKeyPressed)
        send(old, kEventHotKeyReleased, expected: OSStatus(eventNotHandledErr))
        send(current, kEventHotKeyPressed)
        precondition(pending.count == 1)
        send(current, kEventHotKeyReleased)
        pending.removeFirst()()
        checkReleased()

        start()
        send(held[alternate.keyCode]!, kEventHotKeyPressed)
        model.pause()
        checkReleased()
        model.startPresentation()
        checkReleased()
        model.resume()
        start()
        pending.removeFirst()()
        precondition(model.mode.presentation)
        send(held[alternate.keyCode]!, kEventHotKeyPressed)
        pending.removeFirst()()
        checkReleased()

        start()
        precondition(store.load().lastEnabled)
        model.trackingFailed()
        checkReleased()
        precondition(!store.load().lastEnabled && UserDefaults.standard.data(forKey: PreferenceStore.key) == original)
        start()
        let final = held[mandatory.keyCode]!
        send(final, kEventHotKeyPressed)
        model.shutDown()
        precondition(held.isEmpty)
        send(final, kEventHotKeyReleased, expected: OSStatus(eventNotHandledErr))
        var delivered = false
        keys.onFire = { _ in delivered = true }
        pending.removeFirst()()
        precondition(!delivered && pending.isEmpty)
        print("Carbon shortcut recovery and isolated tracking failure passed.")
    }

    private static func send(_ id: EventHotKeyID, _ kind: Int, expected: OSStatus = noErr) {
        var event: EventRef?
        precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), 0, 0, &event) == noErr)
        guard let event else { fatalError("Missing Carbon event") }
        defer { ReleaseEvent(event) }
        var payload = id
        precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject),
                                       EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size,
                                       &payload) == noErr)
        precondition(SendEventToEventTarget(event, GetApplicationEventTarget()) == expected)
    }

    @MainActor
    private static func size(of content: some View, scheme: ColorScheme, larger: Bool,
                             width: CGFloat? = nil) -> CGSize {
        let renderer = ImageRenderer(content: content
            .environment(\.studioLargerText, larger)
            .environment(\.colorScheme, scheme))
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        guard let image = renderer.nsImage else { fatalError("Studio view failed to render") }
        return image.size
    }
}
