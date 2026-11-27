import AppKit
import SwiftUI

@MainActor
final class OnboardingController: NSObject, NSWindowDelegate {
    private let model: OnboardingModel
    private var window: NSWindow?
    private var refreshTask: Task<Void, Never>?

    init(model: OnboardingModel) {
        self.model = model
    }

    func present() {
        let window = window ?? makeWindow()
        self.window = window
        startRefreshing()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        refreshTask?.cancel()
        refreshTask = nil
        model.refresh()
    }

    private func startRefreshing() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [model] in await model.monitorPermissions() }
    }

    private func makeWindow() -> NSWindow {
        let view = OnboardingView(model: model) { [weak self] in self?.window?.close() }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = OnboardingText.title
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }
}
