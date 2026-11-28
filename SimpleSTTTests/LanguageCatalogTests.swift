import Foundation
import Testing
@testable import SimpleSTT

private struct DownloadFailure: Error {}

private actor FakeLanguageAssets: LanguageAssetProviding {
    enum Behavior {
        case succeed
        case fail
        // Reports the given progress values, then waits until released or cancelled.
        case gated(progress: [Double?])
        // Installs the language, cancels its own task, then returns normally like a framework that ignores cancellation.
        case installThenCancelSelf
    }

    private var supported: [String]
    private var installed: [String]
    private var reserved: [String]
    private let equivalent: String?
    private let maximum: Int
    private let behavior: Behavior
    private let failingReleases: Set<String>
    private let cancelOnReservedRead: Bool
    private let cancelAfterReleaseCount: Int?
    private let emptyListsWhenCancelled: Bool
    private var holdNextInstalledRead = false
    private var heldRead: CheckedContinuation<Void, Never>?
    private var isHoldingRead = false
    private var progressHandler: (@Sendable (Double?) -> Void)?
    private(set) var downloadCalls: [String] = []
    private(set) var released: [String] = []
    private var gate: CheckedContinuation<Void, any Error>?
    private var isWaiting = false

    init(
        supported: [String],
        installed: [String],
        reserved: [String] = [],
        equivalent: String? = nil,
        maximum: Int = 5,
        behavior: Behavior = .succeed,
        failingReleases: Set<String> = [],
        cancelOnReservedRead: Bool = false,
        cancelAfterReleaseCount: Int? = nil,
        emptyListsWhenCancelled: Bool = false
    ) {
        self.failingReleases = failingReleases
        self.cancelOnReservedRead = cancelOnReservedRead
        self.cancelAfterReleaseCount = cancelAfterReleaseCount
        self.emptyListsWhenCancelled = emptyListsWhenCancelled
        self.supported = supported
        self.installed = installed
        self.reserved = reserved
        self.equivalent = equivalent
        self.maximum = maximum
        self.behavior = behavior
    }

    // Mimics a framework that returns nothing once the calling task is cancelled.
    private func readable(_ list: [String]) -> [String] {
        emptyListsWhenCancelled && Task.isCancelled ? [] : list
    }

    private func cancelCurrentTask() {
        withUnsafeCurrentTask { $0?.cancel() }
    }

    func supportedIdentifiers() -> [String] { readable(supported) }
    func installedIdentifiers() async -> [String] {
        let snapshot = readable(installed)
        if holdNextInstalledRead {
            holdNextInstalledRead = false
            isHoldingRead = true
            await withCheckedContinuation { heldRead = $0 }
        }
        return snapshot
    }
    func systemEquivalentIdentifier() -> String? { equivalent }
    func reservedIdentifiers() -> [String] {
        if cancelOnReservedRead { cancelCurrentTask() }
        return reserved
    }
    nonisolated func maximumReservedCount() -> Int { maximum }

    func release(_ identifier: String) -> Bool {
        released.append(identifier)
        if let limit = cancelAfterReleaseCount, released.count >= limit { cancelCurrentTask() }
        guard !failingReleases.contains(identifier) else { return false }
        reserved.removeAll { $0 == identifier }
        return true
    }

    var waiting: Bool { isWaiting }
    var holdingRead: Bool { isHoldingRead }

    func holdNextRead() { holdNextInstalledRead = true }
    func setInstalled(_ identifiers: [String]) { installed = identifiers }

    func resumeHeldRead() {
        isHoldingRead = false
        heldRead?.resume()
        heldRead = nil
    }

    func emitProgress(_ fraction: Double?) { progressHandler?(fraction) }

    func download(identifier: String, onProgress: @escaping @Sendable (Double?) -> Void) async throws {
        downloadCalls.append(identifier)
        switch behavior {
        case .succeed:
            installed.append(identifier)
        case .fail:
            throw DownloadFailure()
        case .installThenCancelSelf:
            installed.append(identifier)
            withUnsafeCurrentTask { $0?.cancel() }
        case .gated(let progress):
            progressHandler = onProgress
            progress.forEach(onProgress)
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    gate = continuation
                    isWaiting = true
                }
            } onCancel: {
                Task { await self.cancelGate() }
            }
            installed.append(identifier)
        }
    }

    func finish() {
        isWaiting = false
        gate?.resume()
        gate = nil
    }

    private func cancelGate() {
        isWaiting = false
        gate?.resume(throwing: CancellationError())
        gate = nil
    }
}

struct LanguageReservationTests {
    private static let maximum = 3

    @Test func alreadyReservedTargetReleasesNothing() {
        let plan = LanguageReservation.plan(
            target: "de_DE",
            reserved: ["de_DE", "en_US", "tr_TR"],
            inUse: [],
            maximum: Self.maximum
        )
        #expect(plan == .release([]))
    }

    @Test func freeSlotReleasesNothing() {
        let plan = LanguageReservation.plan(
            target: "de_DE",
            reserved: ["en_US", "tr_TR"],
            inUse: [],
            maximum: Self.maximum
        )
        #expect(plan == .release([]))
    }

    @Test func fullReleasesFirstSortedUnusedLocale() {
        let plan = LanguageReservation.plan(
            target: "de_DE",
            reserved: ["tr_TR", "fr_FR", "en_US"],
            inUse: ["en_US"],
            maximum: Self.maximum
        )
        #expect(plan == .release(["fr_FR"]))
    }

    @Test func fullWithEverythingInUseHasNoSlot() {
        let plan = LanguageReservation.plan(
            target: "de_DE",
            reserved: ["en_US", "fr_FR", "tr_TR"],
            inUse: ["en_US", "fr_FR", "tr_TR"],
            maximum: Self.maximum
        )
        #expect(plan == .noSlotAvailable)
    }

    @Test func severalSlotsToFreeReleaseEnoughUnusedLocalesOnly() {
        let plan = LanguageReservation.plan(
            target: "de_DE",
            reserved: ["en_US", "fr_FR", "tr_TR", "es_ES", "it_IT"],
            inUse: ["en_US"],
            maximum: Self.maximum
        )
        #expect(plan == .release(["es_ES", "fr_FR", "it_IT"]))
    }

    @Test func identifiersCompareAcrossSeparators() {
        let reservedTarget = LanguageReservation.plan(
            target: "de-DE",
            reserved: ["de_DE", "en_US", "tr_TR"],
            inUse: [],
            maximum: Self.maximum
        )
        let inUseAcrossSeparators = LanguageReservation.plan(
            target: "de_DE",
            reserved: ["en_US", "fr_FR", "tr_TR"],
            inUse: ["en-US", "fr-FR", "tr-TR"],
            maximum: Self.maximum
        )
        #expect(reservedTarget == .release([]))
        #expect(inUseAcrossSeparators == .noSlotAvailable)
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LanguageCatalogTests {
    private static let slotMaximum = 3
    private static let waitTimeout: Duration = .seconds(5)
    private static let target = "de_DE"
    private static let halfway = 0.5
    private static let almostDone = 0.9
    private static let settleYields = 100

    private func waitUntil(_ condition: () async -> Bool) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: Self.waitTimeout)
        while clock.now < deadline {
            if await condition() { return }
            await Task.yield()
        }
        Issue.record("Condition not met in time")
    }

    private static func identifiers(_ options: [LanguageOption]?) -> [String] {
        (options ?? []).map(\.identifier).sorted()
    }

    @Test func reloadPopulatesInstalledDownloadableAndSuggestion() async {
        let assets = FakeLanguageAssets(
            supported: ["de_DE", "en-US", "tr_TR"],
            installed: ["en_US", "tr_TR"],
            equivalent: "tr_TR"
        )
        let catalog = LanguageCatalog(provider: assets)
        #expect(catalog.installed == nil)

        await catalog.reload()

        #expect(Self.identifiers(catalog.installed) == ["en_US", "tr_TR"])
        #expect(Self.identifiers(catalog.downloadable) == ["de_DE"])
        #expect(catalog.suggested == "tr_TR")
    }

    @Test func successfulDownloadEndsIdleAndMovesLanguage() async {
        let assets = FakeLanguageAssets(supported: ["de_DE", "en_US"], installed: ["en_US"])
        let catalog = LanguageCatalog(provider: assets)
        await catalog.reload()

        await catalog.download(Self.target, inUse: [])?.value

        #expect(catalog.downloadState == .idle)
        #expect(Self.identifiers(catalog.installed) == ["de_DE", "en_US"])
        #expect(catalog.downloadable.isEmpty)
    }

    @Test func progressReachesObservableState() async {
        let assets = FakeLanguageAssets(
            supported: ["de_DE"],
            installed: [],
            behavior: .gated(progress: [nil, Self.halfway])
        )
        let catalog = LanguageCatalog(provider: assets)
        let task = catalog.download(Self.target, inUse: [])
        #expect(catalog.downloadState == .downloading(identifier: Self.target, fraction: nil))

        await waitUntil { catalog.downloadState == .downloading(identifier: Self.target, fraction: Self.halfway) }
        await waitUntil { await assets.waiting }
        await assets.finish()
        await task?.value

        #expect(catalog.downloadState == .idle)
    }

    @Test func lastProgressValueWins() async {
        let assets = FakeLanguageAssets(
            supported: ["de_DE"],
            installed: [],
            behavior: .gated(progress: [nil, Self.halfway, Self.almostDone])
        )
        let catalog = LanguageCatalog(provider: assets)
        let task = catalog.download(Self.target, inUse: [])
        await waitUntil { await assets.waiting }

        await waitUntil { catalog.downloadState == .downloading(identifier: Self.target, fraction: Self.almostDone) }
        for _ in 0..<Self.settleYields { await Task.yield() }
        #expect(catalog.downloadState == .downloading(identifier: Self.target, fraction: Self.almostDone))
        await assets.finish()
        await task?.value
    }

    @Test func providerErrorEndsFailedWithFixedMessage() async {
        let assets = FakeLanguageAssets(supported: ["de_DE"], installed: [], behavior: .fail)
        let catalog = LanguageCatalog(provider: assets)

        await catalog.download(Self.target, inUse: [])?.value

        #expect(catalog.downloadState == .failed(identifier: Self.target, message: LanguageCatalog.downloadFailedMessage))
    }

    @Test func cancellationEndsIdleWithoutFailure() async {
        let assets = FakeLanguageAssets(supported: ["de_DE"], installed: [], behavior: .gated(progress: []))
        let catalog = LanguageCatalog(provider: assets)
        let task = catalog.download(Self.target, inUse: [])
        await waitUntil { await assets.waiting }

        catalog.cancelDownload()
        await task?.value

        #expect(catalog.downloadState == .idle)
        #expect(Self.identifiers(catalog.installed).isEmpty)
        #expect(Self.identifiers(catalog.downloadable) == [Self.target])
    }

    @Test func secondDownloadWhileRunningIsIgnored() async {
        let assets = FakeLanguageAssets(supported: ["de_DE", "fr_FR"], installed: [], behavior: .gated(progress: []))
        let catalog = LanguageCatalog(provider: assets)
        let first = catalog.download(Self.target, inUse: [])
        await waitUntil { await assets.waiting }

        let second = catalog.download("fr_FR", inUse: [])

        #expect(second == nil)
        #expect(catalog.downloadState == .downloading(identifier: Self.target, fraction: nil))
        await assets.finish()
        await first?.value
        #expect(await assets.downloadCalls == [Self.target])
    }

    @Test func slotLimitFailsWithoutDownloading() async {
        let reserved = ["en_US", "fr_FR", "tr_TR"]
        let assets = FakeLanguageAssets(
            supported: ["de_DE"],
            installed: reserved,
            reserved: reserved,
            maximum: reserved.count
        )
        let catalog = LanguageCatalog(provider: assets)

        await catalog.download(Self.target, inUse: Set(reserved))?.value

        #expect(catalog.downloadState == .failed(identifier: Self.target, message: LanguageCatalog.slotsFullMessage))
        #expect(await assets.downloadCalls.isEmpty)
        #expect(await assets.released.isEmpty)
    }

    @Test func fullSlotsReleaseUnusedLocaleBeforeDownloading() async {
        let reserved = ["en_US", "fr_FR", "tr_TR"]
        let assets = FakeLanguageAssets(
            supported: ["de_DE"],
            installed: reserved,
            reserved: reserved,
            maximum: reserved.count
        )
        let catalog = LanguageCatalog(provider: assets)

        await catalog.download(Self.target, inUse: ["en_US", "tr_TR"])?.value

        #expect(await assets.released == ["fr_FR"])
        #expect(await assets.downloadCalls == [Self.target])
        #expect(catalog.downloadState == .idle)
    }

    @Test func failedReleaseFailsWithSlotsMessageWithoutDownloading() async {
        let reserved = ["en_US", "fr_FR", "tr_TR"]
        let assets = FakeLanguageAssets(
            supported: ["de_DE"],
            installed: reserved,
            reserved: reserved,
            maximum: reserved.count,
            failingReleases: ["fr_FR"]
        )
        let catalog = LanguageCatalog(provider: assets)

        await catalog.download(Self.target, inUse: ["en_US", "tr_TR"])?.value

        #expect(catalog.downloadState == .failed(identifier: Self.target, message: LanguageCatalog.slotsFullMessage))
        #expect(await assets.released == ["fr_FR"])
        #expect(await assets.downloadCalls.isEmpty)
    }

    @Test func secondReleaseFailingEndsFailedAfterFirstRelease() async {
        let reserved = ["en_US", "fr_FR", "tr_TR", "es_ES"]
        let assets = FakeLanguageAssets(
            supported: ["de_DE"],
            installed: reserved,
            reserved: reserved,
            maximum: Self.slotMaximum,
            failingReleases: ["fr_FR"]
        )
        let catalog = LanguageCatalog(provider: assets)

        await catalog.download(Self.target, inUse: ["en_US"])?.value

        #expect(catalog.downloadState == .failed(identifier: Self.target, message: LanguageCatalog.slotsFullMessage))
        #expect(await assets.released == ["es_ES", "fr_FR"])
        #expect(await assets.downloadCalls.isEmpty)
    }

    @Test func cancelBeforeDownloadStartsEndsIdleWithoutDownloading() async {
        let assets = FakeLanguageAssets(supported: ["de_DE"], installed: [], cancelOnReservedRead: true)
        let catalog = LanguageCatalog(provider: assets)

        await catalog.download(Self.target, inUse: [])?.value

        #expect(catalog.downloadState == .idle)
        #expect(await assets.downloadCalls.isEmpty)
        #expect(await assets.released.isEmpty)
    }

    @Test func cancelBetweenReleasesStopsAfterFirstAndEndsIdle() async {
        let reserved = ["en_US", "fr_FR", "tr_TR", "es_ES", "it_IT"]
        let assets = FakeLanguageAssets(
            supported: ["de_DE"],
            installed: reserved,
            reserved: reserved,
            maximum: Self.slotMaximum,
            cancelAfterReleaseCount: 1
        )
        let catalog = LanguageCatalog(provider: assets)

        await catalog.download(Self.target, inUse: ["en_US"])?.value

        #expect(catalog.downloadState == .idle)
        #expect(await assets.released == ["es_ES"])
        #expect(await assets.downloadCalls.isEmpty)
    }

    @Test func cancelledDownloadKeepsInstalledListIntact() async {
        let assets = FakeLanguageAssets(
            supported: ["de_DE", "en_US"],
            installed: ["en_US"],
            behavior: .gated(progress: []),
            emptyListsWhenCancelled: true
        )
        let catalog = LanguageCatalog(provider: assets)
        await catalog.reload()
        let task = catalog.download(Self.target, inUse: [])
        await waitUntil { await assets.waiting }

        catalog.cancelDownload()
        await task?.value

        #expect(catalog.downloadState == .idle)
        #expect(Self.identifiers(catalog.installed) == ["en_US"])
    }

    @Test func severalSlotsToFreeAreReleasedBeforeDownloading() async {
        let reserved = ["en_US", "fr_FR", "tr_TR", "es_ES", "it_IT"]
        let assets = FakeLanguageAssets(
            supported: ["de_DE"],
            installed: reserved,
            reserved: reserved,
            maximum: Self.slotMaximum
        )
        let catalog = LanguageCatalog(provider: assets)

        await catalog.download(Self.target, inUse: ["en_US"])?.value

        #expect(await assets.released == ["es_ES", "fr_FR", "it_IT"])
        #expect(await assets.downloadCalls == [Self.target])
        #expect(catalog.downloadState == .idle)
    }

    @Test func cancelAfterInstallCompletedStillReloadsLists() async {
        let assets = FakeLanguageAssets(
            supported: ["de_DE", "en_US"],
            installed: ["en_US"],
            behavior: .installThenCancelSelf
        )
        let catalog = LanguageCatalog(provider: assets)
        await catalog.reload()

        await catalog.download(Self.target, inUse: [])?.value

        #expect(Self.identifiers(catalog.installed) == ["de_DE", "en_US"])
        #expect(catalog.downloadable.isEmpty)
        #expect(catalog.downloadState == .idle)
    }

    @Test func olderReloadFinishingLastDoesNotOverwriteNewerResult() async {
        let assets = FakeLanguageAssets(supported: ["de_DE", "en_US"], installed: ["en_US"])
        let catalog = LanguageCatalog(provider: assets)
        await assets.holdNextRead()
        let first = Task { await catalog.reload() }
        await waitUntil { await assets.holdingRead }
        await assets.setInstalled(["de_DE", "en_US"])

        await catalog.reload()
        await assets.resumeHeldRead()
        await first.value

        #expect(Self.identifiers(catalog.installed) == ["de_DE", "en_US"])
        #expect(catalog.downloadable.isEmpty)
    }

    @Test func cancelWhileIdleIsNoOp() async {
        let assets = FakeLanguageAssets(supported: ["de_DE"], installed: [])
        let catalog = LanguageCatalog(provider: assets)

        catalog.cancelDownload()

        #expect(catalog.downloadState == .idle)
        #expect(await assets.downloadCalls.isEmpty)
        #expect(await assets.released.isEmpty)
    }

    @Test func reloadDuringDownloadKeepsDownloadingState() async {
        let assets = FakeLanguageAssets(supported: ["de_DE"], installed: [], behavior: .gated(progress: []))
        let catalog = LanguageCatalog(provider: assets)
        let task = catalog.download(Self.target, inUse: [])
        await waitUntil { await assets.waiting }

        await catalog.reload()

        #expect(catalog.downloadState == .downloading(identifier: Self.target, fraction: nil))
        await assets.finish()
        await task?.value
    }

    @Test func progressAfterFinishDoesNotRestoreDownloadingState() async {
        let assets = FakeLanguageAssets(supported: ["de_DE"], installed: [], behavior: .gated(progress: []))
        let catalog = LanguageCatalog(provider: assets)
        let task = catalog.download(Self.target, inUse: [])
        await waitUntil { await assets.waiting }
        await assets.finish()
        await task?.value

        await assets.emitProgress(Self.halfway)
        for _ in 0..<Self.settleYields { await Task.yield() }

        #expect(catalog.downloadState == .idle)
    }

    @Test func downloadIsAllowedAgainAfterFailure() async {
        let assets = FakeLanguageAssets(supported: ["de_DE"], installed: [], behavior: .fail)
        let catalog = LanguageCatalog(provider: assets)
        await catalog.download(Self.target, inUse: [])?.value

        let retry = catalog.download(Self.target, inUse: [])
        await retry?.value

        #expect(retry != nil)
        #expect(await assets.downloadCalls == [Self.target, Self.target])
    }
}
