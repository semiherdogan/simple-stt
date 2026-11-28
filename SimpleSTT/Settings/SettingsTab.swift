enum SettingsTab: String, CaseIterable {
    case general
    case transcription
    case shortcuts
    case about

    var title: String {
        switch self {
        case .general: "General"
        case .transcription: "Transcription"
        case .shortcuts: "Shortcuts"
        case .about: "About"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .transcription: "waveform"
        case .shortcuts: "keyboard"
        case .about: "info.circle"
        }
    }
}
