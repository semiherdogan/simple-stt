import SwiftUI

enum OverlayStyle {
    static let cornerRadius: CGFloat = 14
    static let contentSpacing: CGFloat = 8
    static let horizontalPadding: CGFloat = 14
    static let indicatorSize: CGFloat = 14
    static let recordingDotSize: CGFloat = 8
    static let textSize: CGFloat = 12
    static let timeWidth: CGFloat = 44
    static let shadowRadius: CGFloat = 8
    static let shadowOpacity: Double = 0.4
    static let shadowYOffset: CGFloat = 2
    static let exitDuration: Double = 0.2
    static let transitionDuration: Double = 0.25
    static let spinnerLineWidth: CGFloat = 2
    static let spinnerArc: CGFloat = 0.7
    static let spinnerPeriod: Double = 0.9
    static let fullTurn: Double = 360
    static let messageLineLimit = 1
}

private enum OverlayContentKind: Hashable {
    case recording
    case processing
    case completed
    case cancelled
    case failed

    init(_ state: RecordingState) {
        switch state {
        case .recording: self = .recording
        case .processing, .inserting: self = .processing
        case .completed: self = .completed
        case .cancelled, .idle: self = .cancelled
        case .failed: self = .failed
        }
    }

    var hasWings: Bool {
        self == .recording || self == .processing
    }
}

private struct OverlayRowContent: Hashable {
    let kind: OverlayContentKind
    let text: String
}

private struct RowMeasurement: Equatable {
    let content: OverlayRowContent
    let width: CGFloat
}

struct OverlayView: View {
    let model: OverlayModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false
    @State private var rowMeasurement: RowMeasurement?

    var body: some View {
        ZStack(alignment: .top) {
            if let placement = model.placement {
                shape(for: placement)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(model.isPresented && hasAppeared ? 1 : 0)
        .animation(.easeInOut(duration: OverlayStyle.exitDuration), value: model.isPresented)
        .onAppear { hasAppeared = true }
    }

    private var kind: OverlayContentKind { OverlayContentKind(model.state) }

    private var rowContent: OverlayRowContent? {
        noWingText.map { OverlayRowContent(kind: kind, text: $0) }
    }

    // A width measured for other content would give the shape the wrong width, so only a match is used.
    private var measuredRowWidth: CGFloat {
        guard let rowContent, rowMeasurement?.content == rowContent else { return .zero }
        return rowMeasurement?.width ?? .zero
    }

    private var shapeStyle: OverlayShapeStyle {
        switch kind {
        case .recording, .processing: .active
        case .completed, .cancelled: .status(contentWidth: measuredRowWidth)
        case .failed: .failure(contentWidth: measuredRowWidth)
        }
    }

    private func shape(for placement: OverlayPlacement) -> some View {
        let size = OverlayLayout.shapeSize(in: placement, style: shapeStyle)
        return Group {
            if let notch = placement.notchSize {
                notchContent(notch: notch)
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .clipShape(notchShape)
                    .background(Color.black, in: notchShape)
                    .background { noWingMeasurement }
            } else {
                topCenterContent
                    .frame(width: size.width, height: size.height)
                    .clipShape(Capsule())
                    .background {
                        // Shadow on the background only, so child views are not shadowed individually.
                        Capsule()
                            .fill(Color.black)
                            .shadow(
                                color: .black.opacity(OverlayStyle.shadowOpacity),
                                radius: OverlayStyle.shadowRadius,
                                y: OverlayStyle.shadowYOffset
                            )
                    }
            }
        }
        .padding(.top, placement.shapeTopInset)
        .animation(reduceMotion ? nil : .smooth(duration: OverlayStyle.transitionDuration), value: size)
    }

    private var notchShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: .zero,
            bottomLeadingRadius: OverlayStyle.cornerRadius,
            bottomTrailingRadius: OverlayStyle.cornerRadius,
            topTrailingRadius: .zero
        )
    }

    private func notchContent(notch: CGSize) -> some View {
        Group {
            if kind.hasWings {
                HStack(spacing: .zero) {
                    indicator
                        .frame(width: wingContentWidth, alignment: .center)
                        .padding(.trailing, OverlayStyle.contentSpacing)
                        .padding(.leading, OverlayStyle.horizontalPadding)
                    Color.clear.frame(width: notch.width)
                    wingText
                        .frame(width: wingContentWidth, alignment: .center)
                        .padding(.leading, OverlayStyle.contentSpacing)
                        .padding(.trailing, OverlayStyle.horizontalPadding)
                }
                .frame(height: notch.height)
            } else {
                VStack(spacing: .zero) {
                    Color.clear.frame(height: notch.height)
                    noWingRow
                }
            }
        }
        .animation(.easeInOut(duration: OverlayStyle.transitionDuration), value: kind)
    }

    private var noWingText: String? {
        switch kind {
        case .failed: model.state.statusText
        case .completed, .cancelled: model.state.overlayText
        case .recording, .processing: nil
        }
    }

    private var noWingRow: some View {
        HStack(spacing: OverlayStyle.contentSpacing) {
            indicator
            if let text = noWingText {
                overlayLabel(text)
                    .lineLimit(OverlayStyle.messageLineLimit)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, OverlayStyle.horizontalPadding)
        .frame(height: OverlayLayout.notchMessageRowHeight)
        .transition(.opacity)
    }

    // Measures the natural single-line width so OverlayLayout can clamp it between notch and panel widths.
    private var noWingMeasurement: some View {
        Group {
            if let rowContent {
                noWingRow
                    .fixedSize()
                    .hidden()
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.width
                    } action: { width in
                        rowMeasurement = RowMeasurement(content: rowContent, width: width)
                    }
                    // Outermost, so a content change recreates the observer and it reports again even at an equal width.
                    .id(rowContent)
            }
        }
    }

    private var wingContentWidth: CGFloat {
        OverlayLayout.wingWidth - OverlayStyle.contentSpacing - OverlayStyle.horizontalPadding
    }

    private var topCenterContent: some View {
        HStack(spacing: OverlayStyle.contentSpacing) {
            indicator
            if kind == .failed {
                messageText
            } else {
                wingText
            }
        }
        .padding(.horizontal, OverlayStyle.horizontalPadding)
        .animation(.easeInOut(duration: OverlayStyle.transitionDuration), value: kind)
    }

    private var indicator: some View {
        ZStack {
            switch kind {
            case .recording:
                RecordingIndicator(levelMeter: model.levelMeter)
            case .processing:
                ProcessingIndicator(reduceMotion: reduceMotion)
            case .completed:
                symbol(MenuBarSymbol.completed, color: .green)
            case .cancelled:
                symbol(MenuBarSymbol.cancelled, color: .white)
            case .failed:
                symbol(MenuBarSymbol.failed, color: .yellow)
            }
        }
        .id(kind)
        .transition(.opacity)
    }

    @ViewBuilder
    private var wingText: some View {
        switch kind {
        case .recording:
            ElapsedTimeText()
                .id(kind)
                .transition(.opacity)
        case .processing, .completed, .cancelled, .failed:
            if let text = model.state.overlayText {
                overlayLabel(text)
                    .id(text)
                    .transition(.opacity)
            }
        }
    }

    private var messageText: some View {
        overlayLabel(model.state.statusText)
            .lineLimit(OverlayStyle.messageLineLimit)
            .truncationMode(.middle)
            .transition(.opacity)
    }

    private func overlayLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: OverlayStyle.textSize, weight: .medium))
            .foregroundStyle(.white)
    }

    private func symbol(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: OverlayStyle.indicatorSize, weight: .bold))
            .foregroundStyle(color)
    }
}

private struct ElapsedTimeText: View {
    @State private var start = Date()

    var body: some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false, showsHours: false)
            .font(.system(size: OverlayStyle.textSize, weight: .medium).monospacedDigit())
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .frame(width: OverlayStyle.timeWidth, alignment: .center)
    }
}

private struct RecordingIndicator: View {
    let levelMeter: AudioLevelMeter

    var body: some View {
        HStack(spacing: OverlayStyle.contentSpacing) {
            Circle()
                .fill(Color.red)
                .frame(width: OverlayStyle.recordingDotSize, height: OverlayStyle.recordingDotSize)
            WaveformView(levelMeter: levelMeter)
        }
    }
}

private struct ProcessingIndicator: View {
    let reduceMotion: Bool
    @State private var isSpinning = false

    var body: some View {
        if reduceMotion {
            Image(systemName: MenuBarSymbol.processing)
                .font(.system(size: OverlayStyle.indicatorSize, weight: .bold))
                .foregroundStyle(.white)
        } else {
            Circle()
                .trim(from: .zero, to: OverlayStyle.spinnerArc)
                .stroke(Color.white, style: StrokeStyle(lineWidth: OverlayStyle.spinnerLineWidth, lineCap: .round))
                .frame(width: OverlayStyle.indicatorSize, height: OverlayStyle.indicatorSize)
                .rotationEffect(.degrees(isSpinning ? OverlayStyle.fullTurn : .zero))
                .onAppear {
                    withAnimation(.linear(duration: OverlayStyle.spinnerPeriod).repeatForever(autoreverses: false)) {
                        isSpinning = true
                    }
                }
        }
    }
}
