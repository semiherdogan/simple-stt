import SwiftUI

enum WaveformStyle {
    static let framesPerSecond: Double = 30
    static let barWidth: CGFloat = 3
    static let barSpacing: CGFloat = 4
    static let height: CGFloat = 16
    static let minimumBarHeight: CGFloat = 2
    static let riseFactor: Float = 0.6
    static let fallFactor: Float = 0.45
}

enum WaveformPooling {
    static func count(for levelCount: Int) -> Int {
        levelCount / 2 + levelCount % 2
    }

    static func level(at index: Int, in levels: [Float]) -> Float {
        let first = index * 2
        guard first + 1 < levels.count else { return levels[first] }
        return (levels[first] + levels[first + 1]) / 2
    }
}

@MainActor
private final class WaveformSmoother {
    private var levels: [Float] = []

    func step(toward targets: [Float]) -> [Float] {
        let count = WaveformPooling.count(for: targets.count)
        if levels.count != count {
            levels = Array(repeating: .zero, count: count)
        }
        for index in levels.indices {
            let target = WaveformPooling.level(at: index, in: targets)
            let factor = target > levels[index] ? WaveformStyle.riseFactor : WaveformStyle.fallFactor
            levels[index] += (target - levels[index]) * factor
        }
        return levels
    }
}

struct WaveformView: View {
    let levelMeter: AudioLevelMeter
    @State private var smoother = WaveformSmoother()

    private var width: CGFloat {
        let count = CGFloat(WaveformPooling.count(for: levelMeter.capacity))
        return count * WaveformStyle.barWidth + max(0, count - 1) * WaveformStyle.barSpacing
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
