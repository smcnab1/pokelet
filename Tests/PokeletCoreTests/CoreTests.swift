import Carbon.HIToolbox
import XCTest
@testable import PokeletCore

final class CoreTests: XCTestCase {
    func testClickHistoryIsRollingAndBounded() {
        var cadence = ClickCadence()
        XCTAssertEqual(cadence.record(at: 0), 1)
        XCTAssertEqual(cadence.record(at: 0.3), 2)
        XCTAssertEqual(cadence.record(at: 0.6), 3)
        XCTAssertEqual(cadence.record(at: 0.9), 3)
        for _ in 0..<50 { _ = cadence.record(at: 1) }
        XCTAssertEqual(cadence.record(at: 1.1), 8)
        XCTAssertEqual(cadence.record(at: 2), 1)
        XCTAssertEqual(cadence.record(at: 1), 1)
    }

    func testAnimationEnergyRespectsPreferenceAndCaps() {
        XCTAssertLessThan(Intensity.barelyThere.energy(clicks: 1, reactive: true),
                          Intensity.unhinged.energy(clicks: 1, reactive: true))
        XCTAssertGreaterThan(Intensity.playful.energy(clicks: 5, reactive: true),
                             Intensity.playful.energy(clicks: 1, reactive: true))
        XCTAssertEqual(Intensity.playful.energy(clicks: 6, reactive: false),
                       Intensity.playful.energy(clicks: 1, reactive: false))
        XCTAssertEqual(Intensity.unhinged.energy(clicks: 8, reactive: true),
                       Intensity.unhinged.energy(clicks: 800, reactive: true))
    }

    func testEachIntensityIncreasesAndReduceMotionPreventsCelebration() {
        let energies = Intensity.allCases.map { $0.energy(clicks: 2, reactive: true) }
        XCTAssertEqual(Set(energies).count, 5)
        XCTAssertEqual(energies, energies.sorted())
        let prefs = Preferences()
        XCTAssertTrue(ClickResponse(prefs: prefs, count: 6, reduced: false).celebration)
        XCTAssertFalse(ClickResponse(prefs: prefs, count: 6, reduced: true).celebration)
    }

    func testSparklesRequireVisibleImpactEffects() {
        var prefs = Preferences()
        func celebrates(_ count: Int = 6) -> Bool {
            ClickResponse(prefs: prefs, count: count, reduced: false).celebration
        }
        XCTAssertFalse(celebrates(5))
        XCTAssertTrue(celebrates())
        prefs.animate = false
        XCTAssertFalse(celebrates())
        prefs.animate = true
        prefs.effects = false
        XCTAssertFalse(celebrates())
        prefs.effects = true
        prefs.intensity = .barelyThere
        XCTAssertFalse(celebrates())
        XCTAssertTrue(prefs.celebration)
    }

    func testClickOnlyDurationPreservesLegacySettingsAndBoundsUnknownValues() throws {
        var prefs = Preferences()
        prefs.style = .catPaw
        prefs.clickOnly = true
        let legacy = try JSONEncoder().encode(prefs)
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(Preferences.self, from: legacy).clickDuration.seconds, 0.43)
        for (choice, seconds) in [(ClickDuration.brief, 0.43), (.oneSecond, 1), (.twoSeconds, 2)] {
            prefs.clickDuration = choice
            let restored = try decoder.decode(Preferences.self, from: JSONEncoder().encode(prefs))
            XCTAssertEqual(restored.clickDuration.seconds, seconds)
            XCTAssertEqual(restored.style, .catPaw)
        }
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        json["savedClickMilliseconds"] = -100
        let restored = try decoder.decode(Preferences.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored.clickDuration, .brief)
        XCTAssertEqual(restored.style, .catPaw)
    }

    func testSettingsRoundTripAndReset() throws {
        let suite = "PokeletTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferenceStore(defaults: defaults)
        var prefs = store.load()
        XCTAssertFalse(prefs.soundEnabled)
        XCTAssertFalse(prefs.lastEnabled)
        prefs.style = .catPaw
        prefs.palette = .custom
        prefs.customColour = 0xAA04BB
        prefs.size = 88
        prefs.sound = .wood
        prefs.reducedMotion = true
        prefs.largerStudioText = true
        prefs.restoreEnabled = true
        prefs.lastEnabled = true
        prefs.pointerShortcut = .init(keyCode: 1, modifiers: Shortcut.pointerDefault.modifiers)
        store.save(prefs)
        XCTAssertEqual(PreferenceStore(defaults: defaults).load(), prefs)
        store.reset()
        XCTAssertEqual(store.load(), Preferences())
    }

    func testPointerShortcutDefaultAndSavedLegacyBinding() throws {
        let suite = "PokeletTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferenceStore(defaults: defaults)
        let expected = Shortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(optionKey | cmdKey))
        let legacy = Shortcut(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(controlKey | optionKey))

        var prefs = store.load()
        XCTAssertEqual(prefs.pointerShortcut, expected)
        XCTAssertEqual(prefs.pointerShortcut.title, "⌥⌘P")
        prefs.pointerShortcut = legacy
        store.save(prefs)
        XCTAssertEqual(store.load().pointerShortcut, legacy)

        store.reset()
        XCTAssertEqual(store.load().pointerShortcut, expected)
    }

    func testVersionOnePreferencesWithoutCustomColourArePreserved() throws {
        let suite = "PokeletTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferenceStore(defaults: defaults)
        var original = Preferences()
        original.palette = .mint
        original.keepNative = false
        original.restoreEnabled = true
        original.size = 99
        let encoded = try JSONEncoder().encode(original)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "customColour")
        defaults.set(try JSONSerialization.data(withJSONObject: legacy), forKey: PreferenceStore.key)
        XCTAssertEqual(store.load(), original)
    }

    func testMalformedSettingsAndRangeRecovery() throws {
        let suite = "PokeletTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PreferenceStore(defaults: defaults)
        defaults.set(Data([0, 1, 2]), forKey: PreferenceStore.key)
        XCTAssertEqual(store.load(), Preferences())
        var prefs = Preferences()
        prefs.size = 1000
        prefs.volume = -1
        store.save(prefs)
        XCTAssertEqual(store.load().size, Preferences.sizeRange.upperBound)
        XCTAssertEqual(store.load().volume, 0)
    }

    func testPresentationRequiresVerifiedTapAndDoesNotChangePointerIntent() {
        var mode = InteractionMode()
        XCTAssertFalse(mode.startPresentation(tapReady: false))
        XCTAssertFalse(mode.showsPointer)
        XCTAssertTrue(mode.startPresentation(tapReady: true))
        XCTAssertTrue(mode.showsPointer)
        XCTAssertTrue(mode.presentation)
        mode.stopPresentation()
        XCTAssertFalse(mode.showsPointer)
        mode.setPointer(true)
        XCTAssertTrue(mode.startPresentation(tapReady: true))
        mode.stopPresentation()
        XCTAssertTrue(mode.showsPointer)
        _ = mode.startPresentation(tapReady: true)
        mode.setPointer(false)
        XCTAssertFalse(mode.presentation)
        XCTAssertFalse(mode.showsPointer)
    }

    func testSuppressionKeepsExistingDragsAndPairsSuppressedButtons() {
        var buttons = PresentationButtons()
        XCTAssertFalse(buttons.blocks(button: 0, phase: .drag))
        XCTAssertFalse(buttons.blocks(button: 0, phase: .up))
        XCTAssertTrue(buttons.blocks(button: 0, phase: .down))
        XCTAssertTrue(buttons.blocks(button: 0, phase: .drag))
        XCTAssertTrue(buttons.blocks(button: 0, phase: .up))
        XCTAssertFalse(buttons.blocks(button: 0, phase: .up))
        XCTAssertTrue(buttons.blocks(button: 1, phase: .down))
        XCTAssertFalse(buttons.blocks(button: 0, phase: .drag))
    }
}
