import Foundation
import Testing
@testable import SimpleSTT

private let failureMessage = "registration failed"

private struct LoginItemFailure: LocalizedError {
    var errorDescription: String? { failureMessage }
}

@MainActor
private final class FakeLoginItemService: LoginItemService {

    var status: LoginItemStatus
    var resultAfterRegister: LoginItemStatus = .enabled
    var registerError: (any Error)?
    var unregisterError: (any Error)?
    var statusAfterRegisterError: LoginItemStatus?
    var statusAfterUnregisterError: LoginItemStatus?
    private(set) var registerCalls = 0
    private(set) var unregisterCalls = 0

    init(status: LoginItemStatus = .disabled) {
        self.status = status
    }

    func register() throws {
        registerCalls += 1
        if let registerError {
            if let statusAfterRegisterError { status = statusAfterRegisterError }
            throw registerError
        }
        status = resultAfterRegister
    }

    func unregister() throws {
        unregisterCalls += 1
        if let unregisterError {
            if let statusAfterUnregisterError { status = statusAfterUnregisterError }
            throw unregisterError
        }
        status = .disabled
    }
}

@MainActor
struct LaunchAtLoginTests {
    @Test(arguments: [
        (LoginItemStatus.enabled, true),
        (LoginItemStatus.disabled, false),
        (LoginItemStatus.requiresApproval, true),
    ])
    func initialStateFollowsStatus(status: LoginItemStatus, expectedRegistered: Bool) {
        let model = LaunchAtLoginModel(service: FakeLoginItemService(status: status))
        model.reload()
        #expect(model.isRegistered == expectedRegistered)
        #expect(model.errorMessage == nil)
    }

    @Test func enablingRegistersAndReflectsStatus() {
        let service = FakeLoginItemService()
        let model = LaunchAtLoginModel(service: service)
        model.reload()

        model.setEnabled(true)

        #expect(service.registerCalls == 1)
        #expect(model.isRegistered)
        #expect(model.errorMessage == nil)
    }

    @Test func registerErrorLeavesToggleOffAndExposesMessage() {
        let service = FakeLoginItemService()
        service.registerError = LoginItemFailure()
        let model = LaunchAtLoginModel(service: service)
        model.reload()

        model.setEnabled(true)

        #expect(!model.isRegistered)
        #expect(model.errorMessage == failureMessage)
    }

    @Test func requiresApprovalExposesHintAndNoError() {
        let service = FakeLoginItemService()
        service.resultAfterRegister = .requiresApproval
        let model = LaunchAtLoginModel(service: service)
        model.reload()

        model.setEnabled(true)

        #expect(model.isRegistered)
        #expect(model.approvalHint == LaunchAtLoginModel.approvalHint)
        #expect(model.errorMessage == nil)
    }

    @Test func disablingUnregisters() {
        let service = FakeLoginItemService(status: .enabled)
        let model = LaunchAtLoginModel(service: service)
        model.reload()

        model.setEnabled(false)

        #expect(service.unregisterCalls == 1)
        #expect(!model.isRegistered)
        #expect(model.approvalHint == nil)
    }

    @Test func disablingFromRequiresApprovalUnregistersOnly() {
        let service = FakeLoginItemService(status: .requiresApproval)
        let model = LaunchAtLoginModel(service: service)
        model.reload()
        #expect(model.isRegistered)
        #expect(model.approvalHint == LaunchAtLoginModel.approvalHint)

        model.setEnabled(false)

        #expect(service.unregisterCalls == 1)
        #expect(service.registerCalls == 0)
        #expect(!model.isRegistered)
        #expect(model.approvalHint == nil)
    }

    @Test func registerErrorIsClearedByNextSuccessfulAction() {
        let service = FakeLoginItemService()
        service.registerError = LoginItemFailure()
        let model = LaunchAtLoginModel(service: service)
        model.reload()
        model.setEnabled(true)
        #expect(model.errorMessage == failureMessage)

        service.registerError = nil
        model.setEnabled(true)

        #expect(model.errorMessage == nil)
        #expect(model.isRegistered)
    }

    @Test func registerErrorIsClearedByReload() {
        let service = FakeLoginItemService()
        service.registerError = LoginItemFailure()
        let model = LaunchAtLoginModel(service: service)
        model.reload()
        model.setEnabled(true)
        #expect(model.errorMessage == failureMessage)

        model.reload()

        #expect(model.errorMessage == nil)
    }

    @Test func unregisterErrorExposesMessageAndFollowsServiceStatus() {
        let service = FakeLoginItemService(status: .enabled)
        service.unregisterError = LoginItemFailure()
        let model = LaunchAtLoginModel(service: service)
        model.reload()

        model.setEnabled(false)

        #expect(service.unregisterCalls == 1)
        #expect(model.errorMessage == failureMessage)
        #expect(model.isRegistered)
    }

    @Test func registerErrorRereadsStatusWhenServiceChangesIt() {
        let service = FakeLoginItemService()
        service.registerError = LoginItemFailure()
        service.statusAfterRegisterError = .requiresApproval
        let model = LaunchAtLoginModel(service: service)
        model.reload()

        model.setEnabled(true)

        #expect(model.errorMessage == failureMessage)
        #expect(model.isRegistered)
        #expect(model.approvalHint == LaunchAtLoginModel.approvalHint)
    }

    @Test func unregisterErrorRereadsStatusWhenServiceChangesIt() {
        let service = FakeLoginItemService(status: .enabled)
        service.unregisterError = LoginItemFailure()
        service.statusAfterUnregisterError = .disabled
        let model = LaunchAtLoginModel(service: service)
        model.reload()

        model.setEnabled(false)

        #expect(model.errorMessage == failureMessage)
        #expect(!model.isRegistered)
    }
}
