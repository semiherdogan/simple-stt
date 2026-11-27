enum OverlayPosition: String, CaseIterable, Sendable {
    case notch
    case topCenter

    var displayName: String {
        switch self {
        case .notch: "Notch"
        case .topCenter: "Top Center"
        }
    }
}
