import SwiftUI

enum OnboardingText {
    static let title = "Welcome to SimpleSTT"
    static let subtitle = "Hold a shortcut, speak, release. The text is typed where your cursor is."
    static let microphoneTitle = "Microphone"
    static let accessibilityTitle = "Accessibility"
    static let accessibilityCaption = "Needed to detect the shortcut and paste the text."
    static let granted = "Granted"
    static let notGranted = "Not granted"
    static let allowMicrophone = "Allow Microphone"
    static let openMicrophoneSettings = "Open Microphone Settings"
    static let openAccessibilitySettings = "Open Accessibility Settings"
    static let onDeviceEngine = "Audio is transcribed on this Mac and is not sent anywhere. A remote engine can be configured in Settings."
    static let remoteEngine = "Audio is sent to the endpoint configured in Settings."
    static let permissionsMissing = "Dictation will not work until both permissions are granted."
    static let done = "Done"
    static let menuItem = "Setup Guide..."
    static let settingsButtonTitle = "Open Setup Guide"
    static let settingsButtonCaption = "Shows the permissions SimpleSTT needs and how to grant them."

    static func shortcut(_ name: String) -> String {
        "Hold \(name) to dictate. Change it in Settings."
    }
}

enum OnboardingSymbol {
    static let granted = "checkmark.circle.fill"
    static let notGranted = "xmark.circle"
}

struct OnboardingView: View {
    enum Layout {
        static let width: CGFloat = 460
        static let padding: CGFloat = 24
        static let sectionSpacing: CGFloat = 16
        static let rowSpacing: CGFloat = 4
    }

    let model: OnboardingModel
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            VStack(alignment: .leading, spacing: Layout.rowSpacing) {
                Text(OnboardingText.title).font(.title2).bold()
                Text(OnboardingText.subtitle).foregroundStyle(.secondary)
            }

            permissionRow(title: OnboardingText.microphoneTitle, caption: nil, isGranted: model.microphone == .granted) {
                switch model.microphoneAction {
                case .request:
                    Button(OnboardingText.allowMicrophone) {
                        Task { await model.performMicrophoneAction() }
                    }
                case .openSettings:
                    Button(OnboardingText.openMicrophoneSettings) {
                        Task { await model.performMicrophoneAction() }
                    }
                case nil:
                    EmptyView()
                }
            }

            permissionRow(
                title: OnboardingText.accessibilityTitle,
                caption: OnboardingText.accessibilityCaption,
                isGranted: model.isAccessibilityTrusted
            ) {
                if !model.isAccessibilityTrusted {
                    Button(OnboardingText.openAccessibilitySettings) {
                        model.performAccessibilityAction()
                    }
                }
            }

            if let shortcut = model.shortcutDisplayName {
                Text(OnboardingText.shortcut(shortcut))
            }
            Text(engineDescription).foregroundStyle(.secondary)

            if model.isPermissionMissing {
                Text(OnboardingText.permissionsMissing).font(.callout)
            }

            HStack {
                Spacer()
                Button(OnboardingText.done) {
                    model.complete()
                    onDone()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(Layout.padding)
        .frame(width: Layout.width)
    }

    private var engineDescription: String {
        switch model.engineKind {
        case .appleDictation: OnboardingText.onDeviceEngine
        case .openAICompatible: OnboardingText.remoteEngine
        }
    }

    private func permissionRow(
        title: String,
        caption: String?,
        isGranted: Bool,
        @ViewBuilder action: () -> some View
    ) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: Layout.rowSpacing) {
                Text(title).bold()
                if let caption {
                    Text(caption).font(.caption).foregroundStyle(.secondary)
                }
                Label(
                    isGranted ? OnboardingText.granted : OnboardingText.notGranted,
                    systemImage: isGranted ? OnboardingSymbol.granted : OnboardingSymbol.notGranted
                )
            }
            Spacer()
            action()
        }
    }
}
