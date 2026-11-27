import SwiftUI

enum WaveformStyle {
    static let framesPerSecond: Double = 30
    static let barWidth: CGFloat = 2
    static let barSpacing: CGFloat = 1.5
    static let height: CGFloat = 16
    static let minimumBarHeight: CGFloat = 2
    static let riseFactor: Float = 0.6
    static let fallFactor: Float = 0.25
}

@MainActor
private final class WaveformSmoother {
    private var levels: [Float] = []

    func step(toward targets: [Float]) -> [Float] {
        if levels.count != targets.count {
            levels = Array(repeating: .zero, count: targets.count)
        }
        for index in targets.indices {
            let factor = targets[index] > levels[index] ? WaveformStyle.riseFactor : WaveformStyle.fallFactor
            levels[index] += (targets[index] - levels[index]) * factor
        }
        return levels
    }
}

struct WaveformView: View {
    let levelMeter: AudioLevelMeter
    @State private var smoother = WaveformSmoother()

    private var width: CGFloat {
        let count = CGFloat(levelMeter.capacity)
        return count * WaveformStyle.barWidth + (count - 1) * WaveformStyle.barSpacing
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / WaveformStyle.framesPerSecond)) { timeline in
            Canvas { context, size in
                _ = timeline.date
                let levels = smoother.step(toward: levelMeter.snapshot())
                let pitch = WaveformStyle.barWidth + WaveformStyle.barSpacing
                for (index, level) in levels.enumerated() {
                    let barHeight = max(WaveformStyle.minimumBarHeight, CGFloat(level) * size.height)
                    let rect = CGRect(
                        x: CGFloat(index) * pitch,
                        y: (size.height - barHeight) / 2,
                        width: WaveformStyle.barWidth,
                        height: barHeight
                    )
                    context.fill(Path(roundedRect: rect, cornerRadius: WaveformStyle.barWidth / 2), with: .color(.white))
                }
            }
        }
        .frame(width: width, height: WaveformStyle.height)
    }
}
