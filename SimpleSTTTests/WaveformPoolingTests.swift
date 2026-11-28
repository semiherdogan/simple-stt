import CoreGraphics
import Testing
@testable import SimpleSTT

struct WaveformStyleTests {
    @Test func originalRenderingDimensionsAndTiming() {
        let count: CGFloat = 20
        let width = count * WaveformStyle.barWidth + (count - 1) * WaveformStyle.barSpacing

        #expect(WaveformStyle.barWidth == 2)
        #expect(WaveformStyle.barSpacing == 1.5)
        #expect(width == 68.5)
        #expect(WaveformStyle.height == 16)
        #expect(WaveformStyle.minimumBarHeight == 2)
        #expect(WaveformStyle.framesPerSecond == 30)
        #expect(WaveformStyle.riseFactor == 0.6)
        #expect(WaveformStyle.fallFactor == 0.25)
    }
}
