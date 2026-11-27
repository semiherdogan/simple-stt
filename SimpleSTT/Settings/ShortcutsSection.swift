import AppKit
import Carbon.HIToolbox
import SwiftUI

struct ShortcutsSection: View {
    static let title = "Shortcuts"
    static let caption = "Hold the keys to dictate, release to finish. Shortcuts use modifier keys only."
    static let duplicateCaption = "Same keys as another shortcut. The first one wins."
    static let emptyShortcutLabel = "Record shortcut"
    static let capturingLabel = "Press keys, then release"
    static let chooseLanguageLabel = "Choose language"
    static let installedLanguagesCaption = "Only languages installed on this Mac are listed."

    private enum Symbol {
        static let delete = "minus.circle"
    }

    @Bindable var settings: SettingsStore
    let captureState: ShortcutCaptureState

    @State private var recorder = ShortcutRecorder()
    @State private var languageOptions: [LanguageOption]?
    @State private var suggestedLanguage: String?

    var body: some View {
        Section(Self.title) {
            let duplicates = Self.duplicateIDs(in: settings.shortcuts)
            ForEach($settings.shortcuts) { $binding in
                HStack {
                    Button(label(for: binding)) {
                        toggleCapture(for: binding)
                    }
                    Spacer()
                    if settings.engineKind == .appleDictation {
                        languagePicker(selection: $binding.language)
                    }
                    Button("Delete shortcut", systemImage: Symbol.delete) {
                        remove(binding.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .disabled(!Self.canDelete(binding.id, in: settings.shortcuts))
                }
                if duplicates.contains(binding.id) {
                    Text(Self.duplicateCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Button("Add shortcut") {
                settings.shortcuts.append(
                    ShortcutBinding(language: suggestedLanguage ?? ShortcutBinding.unsetLanguage)
                )
            }
            Text(Self.caption)
                .font(.caption)
                .foregroundStyle(.secondary)
            if settings.engineKind == .appleDictation {
                Text(Self.installedLanguagesCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: settings.engineKind) {
            guard settings.engineKind == .appleDictation else { return }
            async let installed = LanguageOption.installed()
            async let suggested = LanguageOption.suggested()
            languageOptions = await installed
            let suggestion = await suggested
            suggestedLanguage = suggestion
            settings.fillUnsetLanguages(with: suggestion)
        }
        .onDisappear { recorder.end() }
    }

    nonisolated static func canDelete(_ id: ShortcutBinding.ID, in bindings: [ShortcutBinding]) -> Bool {
        bindings.contains { $0.id != id && !$0.keys.isEmpty }
    }

    // A row duplicates when an earlier row has the same non-empty keys.
    nonisolated static func duplicateIDs(in bindings: [ShortcutBinding]) -> Set<ShortcutBinding.ID> {
        var seen: Set<Set<ModifierKey>> = []
        var duplicates: Set<ShortcutBinding.ID> = []
        for binding in bindings where !binding.keys.isEmpty {
            if !seen.insert(binding.keys).inserted {
                duplicates.insert(binding.id)
            }
        }
        return duplicates
    }

    private func languagePicker(selection: Binding<String>) -> some View {
        Picker("Language", selection: selection) {
            if selection.wrappedValue == ShortcutBinding.unsetLanguage {
                Text(Self.chooseLanguageLabel).tag(ShortcutBinding.unsetLanguage)
            }
            ForEach(
                LanguageOption.displayed(languageOptions, selected: selection.wrappedValue),
                id: \.self
            ) { option in
                Text(option.label).tag(option.identifier)
            }
        }
        .labelsHidden()
        .fixedSize()
    }

    private func label(for binding: ShortcutBinding) -> String {
        if recorder.capturingID == binding.id { return Self.capturingLabel }
        return binding.keys.isEmpty ? Self.emptyShortcutLabel : binding.displayName
    }

    private func toggleCapture(for binding: ShortcutBinding) {
        guard recorder.capturingID != binding.id else {
            recorder.end()
            return
        }
        let id = binding.id
        let original = binding.keys
        recorder.begin(id, captureState: captureState) { outcome in
            guard let index = settings.shortcuts.firstIndex(where: { $0.id == id }) else { return }
            settings.shortcuts[index].keys = outcome.keys(replacing: original)
        }
    }

    private func remove(_ id: ShortcutBinding.ID) {
        if recorder.capturingID == id {
            recorder.end()
        }
        settings.shortcuts.removeAll { $0.id == id }
    }
}

@MainActor
@Observable
private final class ShortcutRecorder {
    private static let escapeKeyCode = Int(kVK_Escape)

    private(set) var capturingID: ShortcutBinding.ID?

    @ObservationIgnored private var capture = ShortcutCapture()
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var captureState: ShortcutCaptureState?
    @ObservationIgnored private var onFinish: ((ShortcutCapture.Outcome) -> Void)?

    func begin(
        _ id: ShortcutBinding.ID,
        captureState: ShortcutCaptureState,
        onFinish: @escaping (ShortcutCapture.Outcome) -> Void
    ) {
        end()
        capturingID = id
        capture = ShortcutCapture()
        self.captureState = captureState
        self.onFinish = onFinish
        captureState.begin()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            let isFlagsChanged = event.type == .flagsChanged
            let keyCode = Int(event.keyCode)
            let flags = UInt64(event.modifierFlags.rawValue)
            let swallow = MainActor.assumeIsolated {
                self?.handle(isFlagsChanged: isFlagsChanged, keyCode: keyCode, flags: flags) ?? false
            }
            return swallow ? nil : event
        }
        let names: [Notification.Name] = [
            NSApplication.didResignActiveNotification,
            NSWindow.willCloseNotification,
        ]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.end()
                }
            }
        }
    }

    func end() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        onFinish = nil
        capturingID = nil
        captureState?.end()
        captureState = nil
    }

    // Returns whether the event is swallowed.
    private func handle(isFlagsChanged: Bool, keyCode: Int, flags: UInt64) -> Bool {
        let outcome: ShortcutCapture.Outcome
        let swallow: Bool
        if isFlagsChanged {
            outcome = capture.modifiersChanged(pressed: ModifierKey.pressed(inFlags: flags))
            swallow = false
        } else if keyCode == Self.escapeKeyCode {
            outcome = capture.cancel()
            swallow = true
        } else {
            return false
        }
        guard outcome != .pending else { return swallow }
        let finish = onFinish
        end()
        finish?(outcome)
        return swallow
    }
}
