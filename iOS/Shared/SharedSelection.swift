import Foundation

enum SharedSelection {
    static let baseURLKey = "tailscaleBaseURL"
    static let selectedQuotaIDsKey = "selectedQuotaIDs"
    static let selectedProviderKey = "selectedProvider"
    static let selectionCustomizedKey = "quotaSelectionCustomized"

    static var baseURLString: String {
        get { AppGroup.defaults.string(forKey: baseURLKey) ?? "" }
        set { AppGroup.defaults.set(newValue, forKey: baseURLKey) }
    }

    static var selectedQuotaIDs: [String] {
        get { AppGroup.defaults.stringArray(forKey: selectedQuotaIDsKey) ?? [] }
        set { AppGroup.defaults.set(newValue, forKey: selectedQuotaIDsKey) }
    }

    static var selectionIsCustom: Bool {
        get { AppGroup.defaults.bool(forKey: selectionCustomizedKey) }
        set { AppGroup.defaults.set(newValue, forKey: selectionCustomizedKey) }
    }

    static var selectedProvider: String? {
        get { AppGroup.defaults.string(forKey: selectedProviderKey) }
        set {
            if let newValue, !newValue.isEmpty {
                AppGroup.defaults.set(newValue, forKey: selectedProviderKey)
            } else {
                AppGroup.defaults.removeObject(forKey: selectedProviderKey)
            }
        }
    }

    static func reconciledProvider(_ selected: String?, providers: [String]) -> String? {
        guard let selected, !selected.isEmpty else { return nil }
        return providers.contains(selected) ? selected : nil
    }

    static func resolvedQuotas(from payload: UsagePayload, limit: Int? = nil) -> [UsageQuota] {
        let selected = selectedQuotaIDs
        let chosen: [UsageQuota]
        if !selectionIsCustom {
            chosen = payload.quotas
        } else {
            let map = Dictionary(uniqueKeysWithValues: payload.quotas.map { ($0.id, $0) })
            chosen = selected.compactMap { map[$0] }
        }
        if let limit { return Array(chosen.prefix(limit)) }
        return chosen
    }

    static func toggleQuota(_ id: String, enabled: Bool) {
        var ids = selectedQuotaIDs
        if enabled {
            if !ids.contains(id) { ids.append(id) }
        } else {
            ids.removeAll { $0 == id }
        }
        selectedQuotaIDs = ids
        selectionIsCustom = true
    }
}
