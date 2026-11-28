import Foundation
import Observation

protocol LanguageAssetProviding: Sendable {
    func supportedIdentifiers() async -> [String]
    func installedIdentifiers() async -> [String]
    func systemEquivalentIdentifier() async -> String?
    func reservedIdentifiers() async -> [String]
    func maximumReservedCount() -> Int
    func release(_ identifier: String) async -> Bool
    func download(identifier: String, onProgress: @escaping @Sendable (Double?) -> Void) async throws
}

enum LanguageReservation {
    enum Plan: Equatable {
        case release([String])
        case noSlotAvailable
    }

    static func plan(target: String, reserved: [String], inUse: Set<String>, maximum: Int) -> Plan {
        let targetKey = LanguageOption.comparisonKey(target)
        let reservedKeys = reserved.map(LanguageOption.comparisonKey)
        if reservedKeys.contains(targetKey) || reserved.count < maximum {
            return .release([])
        }
        let inUseKeys = Set(inUse.map(LanguageOption.comparisonKey))
        let needed = reserved.count - maximum + 1
        let releasable = reserved.sorted().filter { identifier in
            let key = LanguageOption.comparisonKey(identifier)
            return key != targetKey && !inUseKeys.contains(key)
        }
        guard releasable.count >= needed else { return .noSlotAvailable }
        return .release(Array(releasable.prefix(needed)))
    }
}

@MainActor
@Observable
final class LanguageCatalog {
    static let slotsFullMessage = "All language slots are in use. Remove a language from a shortcut to add another one."
    static let downloadFailedMessage = "The download failed. Check your internet connection and try again."

    enum DownloadState: Equatable {
        case idle
        // nil because the framework reports no fraction while the size is unknown, and a made up value would mislead.
        case downloading(identifier: String, fraction: Double?)
        case failed(identifier: String, message: String)
    }

    private(set) var installed: [LanguageOption]?
    private(set) var suggested: String?
    private(set) var downloadable: [LanguageOption] = []
    private(set) var downloadState: DownloadState = .idle

    @ObservationIgnored private let provider: any LanguageAssetProviding
    @ObservationIgnored private var downloadTask: Task<Void, Never>?
    @ObservationIgnored private var activeDownload: UUID?
    @ObservationIgnored private var reloadGeneration = 0

    init(provider: any LanguageAssetProviding = LiveLanguageAssetProvider()) {
        self.provider = provider
    }

    var isDownloading: Bool {
        if case .downloading = downloadState { return true }
        return false
    }

    func reload() async {
        reloadGeneration += 1
        let generation = reloadGeneration
        let provider = provider
        async let installedIdentifiers = provider.installedIdentifiers()
        async let supportedIdentifiers = provider.supportedIdentifiers()
        async let equivalent = provider.systemEquivalentIdentifier()
        let installedList = await installedIdentifiers
        let supportedList = await supportedIdentifiers
        let equivalentIdentifier = await equivalent
        // An older reload that finishes after a newer one must not overwrite its fresher result.
        guard generation == reloadGeneration else { return }
        let installedKeys = Set(installedList.map(LanguageOption.comparisonKey))
        let missing = supportedList.filter { !installedKeys.contains(LanguageOption.comparisonKey($0)) }
        // Assigned together after every await so observers never see a half updated catalog.
        suggested = LanguageOption.suggested(
            systemEquivalent: equivalentIdentifier,
            preferred: Locale.preferredLanguages,
            installed: installedList
        )
        downloadable = LanguageOption.options(for: missing)
        installed = LanguageOption.options(for: installedList)
    }

    // One download at a time: a second request returns nil instead of racing the first for the same slots.
    @discardableResult
    func download(_ identifier: String, inUse: Set<String>) -> Task<Void, Never>? {
        guard downloadTask == nil else { return nil }
        let id = UUID()
        activeDownload = id
        downloadState = .downloading(identifier: identifier, fraction: nil)
        let task = Task { [weak self] in
            guard let self else { return }
            await performDownload(identifier, inUse: inUse, id: id)
        }
        downloadTask = task
        return task
    }

    func cancelDownload() {
        downloadTask?.cancel()
    }

    private func performDownload(_ identifier: String, inUse: Set<String>, id: UUID) async {
        defer {
            if activeDownload == id {
                activeDownload = nil
                downloadTask = nil
            }
        }
        let reserved = await provider.reservedIdentifiers()
        guard !Task.isCancelled else {
            downloadState = .idle
            return
        }
        let plan = LanguageReservation.plan(
            target: identifier,
            reserved: reserved,
            inUse: inUse,
            maximum: provider.maximumReservedCount()
        )
        switch plan {
        case .noSlotAvailable:
            downloadState = .failed(identifier: identifier, message: Self.slotsFullMessage)
            return
        case .release(let identifiers):
            for released in identifiers {
                guard !Task.isCancelled else {
                    downloadState = .idle
                    return
                }
                guard await provider.release(released) else {
                    downloadState = Task.isCancelled
                        ? .idle
                        : .failed(identifier: identifier, message: Self.slotsFullMessage)
                    return
                }
            }
        }
        guard !Task.isCancelled else {
            downloadState = .idle
            return
        }
        let (progress, continuation) = AsyncStream<Double?>.makeStream()
        let progressConsumer = Task { [weak self] in
            for await fraction in progress {
                self?.receiveProgress(fraction, id: id)
            }
        }
        defer {
            continuation.finish()
            progressConsumer.cancel()
        }
        var outcome = DownloadState.idle
        do {
            try await provider.download(identifier: identifier, onProgress: Self.progressHandler(continuation))
        } catch {
            if !(Task.isCancelled || error is CancellationError) {
                outcome = .failed(identifier: identifier, message: Self.downloadFailedMessage)
            }
        }
        // The install may have completed even when the download ended in cancellation or failure.
        // An unstructured task does not inherit this task's cancellation, so the list reads run to completion.
        await Task { await self.reload() }.value
        downloadState = outcome
    }

    // Built outside the main actor: the observation calls it on an arbitrary thread, and a closure formed in a main actor context traps there.
    private nonisolated static func progressHandler(
        _ continuation: AsyncStream<Double?>.Continuation
    ) -> @Sendable (Double?) -> Void {
        { fraction in
            continuation.yield(fraction)
        }
    }

    private func receiveProgress(_ fraction: Double?, id: UUID) {
        guard activeDownload == id, case .downloading(let identifier, _) = downloadState else { return }
        downloadState = .downloading(identifier: identifier, fraction: fraction)
    }
}
