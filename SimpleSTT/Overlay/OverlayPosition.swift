enum OverlayPosition: String, CaseIterable, Sendable {
    case notch
    case topCenter
    case bottomCenter

    var displayName: String {
        switch self {
        case .notch: "Notch"
        case .topCenter: "Top Center"
        case .bottomCenter: "Bottom Center"
        }
    }
}
