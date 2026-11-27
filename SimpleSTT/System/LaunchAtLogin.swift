import Observation
import ServiceManagement

enum LoginItemStatus: Equatable {
    case enabled
    case disabled
    case requiresApproval
}

@MainActor
protocol LoginItemService {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
}

@MainActor
struct LiveLoginItemService: LoginItemService {
    var status: LoginItemStatus {
        switch SMAppService.mainApp.status {
        case .enabled:
            .enabled
        case .requiresApproval:
            .requiresApproval
        case .notRegistered, .notFound:
            .disabled
        @unknown default:
            .disabled
        }
    }

    func register() throws {
        try SMAppService.mainApp.register()
    }

    func unregister() throws {
        try SMAppService.mainApp.unregister()
    }
}

@MainActor
@Observable
final class LaunchAtLoginModel {
    static let approvalHint = "Allow SimpleSTT in System Settings, General, Login Items."

    @ObservationIgnored private let service: any LoginItemService

    private(set) var status = LoginItemStatus.disabled
    private(set) var errorMessage: String?

    init(service: any LoginItemService = LiveLoginItemService()) {
        self.service = service
    }

    // A login item awaiting approval is still registered, so it must stay withdrawable.
    var isRegistered: Bool {
        switch status {
        case .enabled, .requiresApproval:
            true
        case .disabled:
            false
        }
    }

    var approvalHint: String? {
        status == .requiresApproval ? Self.approvalHint : nil
    }

    func reload() {
        errorMessage = nil
        status = service.status
    }

    func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        status = service.status
    }
}
