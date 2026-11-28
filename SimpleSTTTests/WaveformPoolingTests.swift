import Testing
@testable import SimpleSTT

struct WaveformPoolingTests {
    @Test func poolsConsecutiveLevelsInOrderAndKeepsRemainder() {
        let levels: [Float] = [0, 0.5, 0.5, 1, 0.125]
        let count = WaveformPooling.count(for: levels.count)

        #expect(count == 3)
        #expect((0..<count).map { WaveformPooling.level(at: $0, in: levels) } == [0.25, 0.75, 0.125])
        #expect(WaveformPooling.count(for: 0) == 0)
    }
}
