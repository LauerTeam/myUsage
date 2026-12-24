import Foundation
import WidgetKit
import Combine

@MainActor
final class UsageStore: ObservableObject {
    @Published var snapshot: CachedSnapshot?
    @Published var lastError: String?
    @Published var isRefreshing = false
    @Published var isOffline = false
    @Published var now = Date()
    @Published var baseURLString: String
    @Published var selectedQuotaIDs: [String]
    @Published var selectionIsCustom: Bool
    @Published var selectedProvider: String?

    private var timer: Timer?

    init() {
        baseURLString = SharedSelection.baseURLString
        selectedQuotaIDs = SharedSelection.selectedQuotaIDs
        selectionIsCustom = SharedSelection.selectionIsCustom
        selectedProvider = SharedSelection.selectedProvider
        snapshot = Self.cachedSnapshot(for: baseURLString)
        reconcileProviderFilter()
        startClock()
    }

    var payload: UsagePayload? { snapshot?.payload }

    var providers: [String] {
        let names = payload?.quotas.map(\.provider) ?? []
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    var visibleQuotas: [UsageQuota] {
        guard let payload else { return [] }
        let filtered: [UsageQuota]
        if let selectedProvider, !selectedProvider.isEmpty {
            filtered = payload.quotas.filter { $0.provider == selectedProvider }
        } else {
            filtered = payload.quotas
        }
        return filtered
    }

    var widgetQuotas: [UsageQuota] {
        guard let payload else { return [] }
        return SharedSelection.resolvedQuotas(from: payload)
    }

    func startClock() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.now = Date()
            }
        }
    }

    func saveBaseURL(_ raw: String) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            applySourceChange("")
            return
        }
        let normalized = try TailscaleURL.normalizeBase(trimmed)
        applySourceChange(normalized.absoluteString)
    }

    private func applySourceChange(_ newBase: String) {
        let previousSource = UsageClient.configuredUsageURL(from: baseURLString)?.absoluteString
        let nextSource = UsageClient.configuredUsageURL(from: newBase)?.absoluteString
        baseURLString = newBase
        SharedSelection.baseURLString = newBase
        if previousSource != nextSource {
            UsageClient.clearSource()
            snapshot = nil
            lastError = nil
            isOffline = false
            setProvider(nil)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func reconcileProviderFilter() {
        let next = SharedSelection.reconciledProvider(selectedProvider, providers: providers)
        if next != selectedProvider {
            setProvider(next)
        }
    }

    private static func cachedSnapshot(for baseURLString: String) -> CachedSnapshot? {
        guard let source = UsageClient.configuredUsageURL(from: baseURLString)?.absoluteString else {
            UsageCache.clearIfMismatched(sourceURL: nil)
            return nil
        }
        UsageCache.clearIfMismatched(sourceURL: source)
        return UsageCache.load(matching: source)
    }

    func setProvider(_ name: String?) {
        selectedProvider = name
        SharedSelection.selectedProvider = name
    }

    func toggleQuota(_ id: String, enabled: Bool) {
        SharedSelection.toggleQuota(id, enabled: enabled)
        selectedQuotaIDs = SharedSelection.selectedQuotaIDs
        selectionIsCustom = SharedSelection.selectionIsCustom
        WidgetCenter.shared.reloadAllTimelines()
    }

    func isQuotaSelected(_ id: String) -> Bool {
        !selectionIsCustom || selectedQuotaIDs.contains(id)
    }

    func setQuotaSelected(_ id: String, enabled: Bool, allIDs: [String]) {
        if !selectionIsCustom {
            selectedQuotaIDs = allIDs
            SharedSelection.selectedQuotaIDs = allIDs
            SharedSelection.selectionIsCustom = true
            selectionIsCustom = true
        }
        toggleQuota(id, enabled: enabled)
    }

    func refresh() async {
        isRefreshing = true
        now = Date()
        defer { isRefreshing = false }

        let requested = baseURLString
        let result = await UsageClient.refresh(baseURLString: requested)
        guard requested == baseURLString else { return }
        switch result {
        case .live(let live):
            snapshot = live
            lastError = nil
            isOffline = false
        case .cached(let cached, let error):
            snapshot = cached
            lastError = error
            isOffline = true
        case .empty(let error):
            snapshot = nil
            lastError = error
            isOffline = true
        }
        reconcileProviderFilter()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
