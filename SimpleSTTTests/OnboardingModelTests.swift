import Foundation
import Testing
@testable import SimpleSTT

@MainActor
final class FakeOnboardingPermissions: OnboardingPermissionProviding {
    var microphoneAuthorization: MicrophoneAuthorization
    var isAccessibilityTrustedNow: Bool
    var authorizationAfterRequest: MicrophoneAuthorization = .granted
    private(set) var microphoneRequests = 0
    private(set) var accessibilityPrompts = 0
    private(set) var microphoneSettingsOpened = 0
    private(set) var accessibilitySettingsOpened = 0

    init(microphone: MicrophoneAuthorization, isAccessibilityTrusted: Bool) {
        microphoneAuthorization = microphone
        isAccessibilityTrustedNow = isAccessibilityTrusted
    }

    func requestMicrophoneAccess() async {
        microphoneRequests += 1
        microphoneAuthorization = authorizationAfterRequest
    }

    func promptAccessibility() { accessibilityPrompts += 1 }
    func openMicrophoneSettings() { microphoneSettingsOpened += 1 }
    func openAccessibilitySettings() { accessibilitySettingsOpened += 1 }
}

@MainActor
struct OnboardingModelTests {
    private static let suitePrefix = "SimpleSTTTests.OnboardingModel."
    nonisolated private static let microphoneStates: [MicrophoneAuthorization] = [.notDetermined, .granted, .denied]

    private struct Fixture {
        let settings: SettingsStore
        let permissions: FakeOnboardingPermissions
        let model: OnboardingModel
    }

    private func withFixture(
        microphone: MicrophoneAuthorization = .notDetermined,
        isAccessibilityTrusted: Bool = false,
        hasCompletedOnboarding: Bool = false,
        _ body: (Fixture) async throws -> Void
    ) async rethrows {
        let name = Self.suitePrefix + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SettingsStore(defaults: defaults)
        settings.hasCompletedOnboarding = hasCompletedOnboarding
        let permissions = FakeOnboardingPermissions(microphone: microphone, isAccessibilityTrusted: isAccessibilityTrusted)
        let model = OnboardingModel(permissions: permissions, settings: settings)
        try await body(Fixture(settings: settings, permissions: permissions, model: model))
    }

    private static func expectedLaunchAction(
        hasCompletedOnboarding: Bool,
        microphone: MicrophoneAuthorization,
        isAccessibilityTrusted: Bool
    ) -> OnboardingModel.LaunchAction {
        if hasCompletedOnboarding { return .none }
        if microphone == .granted && isAccessibilityTrusted { return .completeSilently }
        return .present
    }

    @Test(arguments: [false, true], microphoneStates)
    func launchActionCoversEveryCombination(hasCompletedOnboarding: Bool, microphone: MicrophoneAuthorization) {
        for isAccessibilityTrusted in [false, true] {
            let action = OnboardingModel.launchAction(
                hasCompletedOnboarding: hasCompletedOnboarding,
                microphone: microphone,
                isAccessibilityTrusted: isAccessibilityTrusted
            )
            #expect(action == Self.expectedLaunchAction(
                hasCompletedOnboarding: hasCompletedOnboarding,
                microphone: microphone,
                isAccessibilityTrusted: isAccessibilityTrusted
            ))
        }
    }

    @Test func bothPermissionsGrantedCompletesSilently() async {
        await withFixture(microphone: .granted, isAccessibilityTrusted: true) { fixture in
            #expect(!fixture.model.resolveLaunch())
            #expect(fixture.settings.hasCompletedOnboarding)
        }
    }

    @Test(arguments: [
        (MicrophoneAuthorization.notDetermined, true),
        (.denied, true),
        (.granted, false),
        (.notDetermined, false),
    ])
    func missingPermissionPresentsWithoutCompleting(microphone: MicrophoneAuthorization, isAccessibilityTrusted: Bool) async {
        await withFixture(microphone: microphone, isAccessibilityTrusted: isAccessibilityTrusted) { fixture in
            #expect(fixture.model.resolveLaunch())
            #expect(!fixture.settings.hasCompletedOnboarding)
            #expect(fixture.permissions.microphoneRequests == 0)
            #expect(fixture.permissions.accessibilityPrompts == 0)
        }
    }

    @Test func completedOnboardingNeverPresents() async {
        await withFixture(hasCompletedOnboarding: true) { fixture in
            #expect(!fixture.model.resolveLaunch())
            #expect(fixture.settings.hasCompletedOnboarding)
        }
    }

    @Test func doneSetsFlag() async {
        await withFixture { fixture in
            fixture.model.complete()
            #expect(fixture.settings.hasCompletedOnboarding)
        }
    }

    @Test func microphoneActionRequestsWhenNotDetermined() async {
        await withFixture(microphone: .notDetermined) { fixture in
            #expect(fixture.model.microphoneAction == .request)
            await fixture.model.performMicrophoneAction()
            #expect(fixture.permissions.microphoneRequests == 1)
            #expect(fixture.permissions.microphoneSettingsOpened == 0)
            #expect(fixture.model.microphone == .granted)
            #expect(fixture.model.microphoneAction == nil)
        }
    }

    @Test func microphoneActionOpensSettingsWhenDenied() async {
        await withFixture(microphone: .denied) { fixture in
            #expect(fixture.model.microphoneAction == .openSettings)
            await fixture.model.performMicrophoneAction()
            #expect(fixture.permissions.microphoneSettingsOpened == 1)
            #expect(fixture.permissions.microphoneRequests == 0)
        }
    }

    @Test func grantedMicrophoneHasNoAction() async {
        await withFixture(microphone: .granted) { fixture in
            #expect(fixture.model.microphoneAction == nil)
        }
    }

    @Test func accessibilityActionPromptsAndOpensPane() async {
        await withFixture { fixture in
            fixture.model.performAccessibilityAction()
            #expect(fixture.permissions.accessibilityPrompts == 1)
            #expect(fixture.permissions.accessibilitySettingsOpened == 1)
        }
    }

    @Test func refreshUpdatesObservableState() async {
        await withFixture(microphone: .notDetermined, isAccessibilityTrusted: false) { fixture in
            #expect(fixture.model.isPermissionMissing)

            fixture.permissions.microphoneAuthorization = .granted
            fixture.permissions.isAccessibilityTrustedNow = true
            fixture.model.refresh()

            #expect(fixture.model.microphone == .granted)
            #expect(fixture.model.isAccessibilityTrusted)
            #expect(!fixture.model.isPermissionMissing)
        }
    }

    @Test(arguments: [
        (MicrophoneAuthorization.granted, true, false),
        (.granted, false, true),
        (.notDetermined, true, true),
        (.denied, true, true),
        (.denied, false, true),
    ])
    func isPermissionMissingReflectsBothPermissions(
        microphone: MicrophoneAuthorization,
        isAccessibilityTrusted: Bool,
        expected: Bool
    ) async {
        await withFixture(microphone: microphone, isAccessibilityTrusted: isAccessibilityTrusted) { fixture in
            #expect(fixture.model.isPermissionMissing == expected)
        }
    }

    @Test func refreshDetectsRevokedPermission() async {
        await withFixture(microphone: .granted, isAccessibilityTrusted: true) { fixture in
            #expect(!fixture.model.isPermissionMissing)

            fixture.permissions.isAccessibilityTrustedNow = false
            fixture.model.refresh()
            #expect(!fixture.model.isAccessibilityTrusted)
            #expect(fixture.model.isPermissionMissing)

            fixture.permissions.isAccessibilityTrustedNow = true
            fixture.permissions.microphoneAuthorization = .denied
            fixture.model.refresh()
            #expect(fixture.model.microphone == .denied)
            #expect(fixture.model.isPermissionMissing)
        }
    }

    @Test func shortcutLineUsesFirstShortcutWithKeys() async {
        await withFixture { fixture in
            fixture.settings.shortcuts = [ShortcutBinding(), ShortcutBinding(keys: [.rightOption])]
            #expect(fixture.model.shortcutDisplayName == ShortcutBinding(keys: [.rightOption]).displayName)
        }
    }
}
