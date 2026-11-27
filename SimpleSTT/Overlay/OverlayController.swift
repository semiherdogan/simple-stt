import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class OverlayModel {
    var state: RecordingState = .idle
    var isPresented = false
    var placement: OverlayPlacement?
    @ObservationIgnored let levelMeter: AudioLevelMeter

    init(levelMeter: AudioLevelMeter) {
        self.levelMeter = levelMeter
    }
}

@MainActor
final class OverlayController {
    // Slightly longer than the exit animation in OverlayView so the window outlives it.
    static let exitDelay: Duration = .milliseconds(300)

    private let model: OverlayModel
    private let positionProvider: @MainActor () -> OverlayPosition
    private lazy var panel = makePanel()
    private var screen: NSScreen?
    private var activePosition: OverlayPosition
    private var hideTask: Task<Void, Never>?

    init(levelMeter: AudioLevelMeter, position: @escaping @MainActor () -> OverlayPosition) {
        model = OverlayModel(levelMeter: levelMeter)
        positionProvider = position
        activePosition = position()
    }

    func update(_ state: RecordingState) {
        guard state != .idle else {
            dismiss()
            return
        }
        hideTask?.cancel()
        hideTask = nil

        if state == .recording {
            activePosition = positionProvider()
            placeOnScreen()
        } else if !isChosenScreenAvailable {
            placeOnScreen()
        }
        guard model.placement != nil else { return }

        model.state = state
        model.isPresented = true
        panel.orderFrontRegardless()
    }

    private var isChosenScreenAvailable: Bool {
        guard let screen else { return false }
        return NSScreen.screens.contains(screen)
    }

    private func placeOnScreen() {
        guard let chosen = Self.chooseScreen() else { return }
        screen = chosen
        let placement = OverlayLayout.resolve(
            position: activePosition,
            screenFrame: chosen.frame,
            visibleFrame: chosen.visibleFrame,
            safeAreaTop: chosen.safeAreaInsets.top,
            auxiliaryLeftWidth: chosen.auxiliaryTopLeftArea?.width,
            auxiliaryRightWidth: chosen.auxiliaryTopRightArea?.width
        )
        model.placement = placement
        panel.setFrame(placement.panelFrame, display: false)
    }

    private func dismiss() {
        guard model.isPresented else { return }
        model.isPresented = false
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: Self.exitDelay)
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
            screen = nil
            hideTask = nil
        }
    }

    private func makePanel() -> OverlayPanel {
        let panel = OverlayPanel()
        let hostingView = NSHostingView(rootView: OverlayView(model: model))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        return panel
    }

    private static func chooseScreen() -> NSScreen? {
        NSScreen.main
            ?? NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            ?? NSScreen.screens.first
    }
}
