import Foundation
import Testing
@testable import SimpleSTT

@MainActor
struct SettingsStoreTests {
    private static let suitePrefix = "SimpleSTTTests.SettingsStore."

    private func withIsolatedDefaults(_ body: (UserDefaults, String) -> Void) {
        let name = Self.suitePrefix + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        body(defaults, name)
    }

    @Test func overlayPositionDefaultsToNotch() {
        withIsolatedDefaults { defaults, _ in
            #expect(SettingsStore(defaults: defaults).overlayPosition == .notch)
        }
    }

    @Test func overlayPositionPersists() {
        withIsolatedDefaults { defaults, _ in
            SettingsStore(defaults: defaults).overlayPosition = .topCenter
            #expect(defaults.string(forKey: SettingsStore.DefaultsKey.overlayPosition) == OverlayPosition.topCenter.rawValue)
            #expect(SettingsStore(defaults: defaults).overlayPosition == .topCenter)
        }
    }

    @Test func unknownStoredOverlayPositionFallsBackToDefault() {
        withIsolatedDefaults { defaults, _ in
            defaults.set("bottom", forKey: SettingsStore.DefaultsKey.overlayPosition)
            #expect(SettingsStore(defaults: defaults).overlayPosition == SettingsStore.defaultOverlayPosition)
        }
    }

    @Test func restoreClipboardDefaultsToTrue() {
        withIsolatedDefaults { defaults, _ in
            #expect(SettingsStore(defaults: defaults).restoreClipboard)
        }
    }

    @Test func restoreClipboardPersists() {
        withIsolatedDefaults { defaults, _ in
            SettingsStore(defaults: defaults).restoreClipboard = false
            #expect(defaults.object(forKey: SettingsStore.DefaultsKey.restoreClipboard) as? Bool == false)
            #expect(!SettingsStore(defaults: defaults).restoreClipboard)
        }
    }

    @Test(arguments: OverlayPosition.allCases)
    func displayNameIsNotEmpty(position: OverlayPosition) {
        #expect(!position.displayName.isEmpty)
    }
}
