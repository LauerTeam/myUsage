import Foundation

enum UsageJSONError: LocalizedError, Equatable {
    case invalidJSON
    case unsupportedVersion(Int)
    case emptyQuotaID
    case duplicateQuotaID(String)
    case emptyProvider
    case emptyLabel
    case invalidPercent
    case invalidWindow
    case invalidTimestamp

    var errorDescription: String? {
        switch self {
        case .invalidJSON: return "Die Datei usage.json ist ungültig."
        case .unsupportedVersion(let v): return "Unbekannte Datenversion \(v)."
        case .emptyQuotaID: return "Ein Kontingent hat keine ID."
        case .duplicateQuotaID(let id): return "Doppelte Kontingent-ID: \(id)."
        case .emptyProvider: return "Ein Kontingent hat keinen Anbieter."
        case .emptyLabel: return "Ein Kontingent hat keine Bezeichnung."
        case .invalidPercent: return "Ein Prozentwert ist ungültig."
        case .invalidWindow: return "Eine Fensterdauer ist ungültig."
        case .invalidTimestamp: return "Ein Zeitstempel ist ungültig."
        }
    }
}

enum UsageJSON {
    static func decode(_ data: Data) throws -> UsagePayload {
        let raw: RawPayload
        do {
            raw = try JSONDecoder().decode(RawPayload.self, from: data)
        } catch {
            throw UsageJSONError.invalidJSON
        }
        return try validate(raw)
    }

    static func encode(_ payload: UsagePayload) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(RawPayload(payload))
    }

    private static func validate(_ raw: RawPayload) throws -> UsagePayload {
        guard raw.version == 1 else { throw UsageJSONError.unsupportedVersion(raw.version) }
        guard raw.generatedAt.isFinite, raw.generatedAt > 0 else { throw UsageJSONError.invalidTimestamp }

        var seen = Set<String>()
        var quotas: [UsageQuota] = []
        quotas.reserveCapacity(raw.quotas.count)

        for item in raw.quotas {
            let id = item.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let provider = item.provider.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { throw UsageJSONError.emptyQuotaID }
            guard seen.insert(id).inserted else { throw UsageJSONError.duplicateQuotaID(id) }
            guard !provider.isEmpty else { throw UsageJSONError.emptyProvider }
            guard !label.isEmpty else { throw UsageJSONError.emptyLabel }
            guard item.usedPercent.isFinite, item.usedPercent >= 0 else { throw UsageJSONError.invalidPercent }
            if let window = item.windowMinutes {
                guard window.isFinite, window > 0 else { throw UsageJSONError.invalidWindow }
            }
            guard item.checkedAt.isFinite, item.checkedAt > 0 else { throw UsageJSONError.invalidTimestamp }
            if let reset = item.resetsAt, !reset.isFinite || reset <= 0 {
                throw UsageJSONError.invalidTimestamp
            }

            quotas.append(UsageQuota(
                id: id,
                provider: provider,
                label: label,
                usedPercent: item.usedPercent,
                windowMinutes: item.windowMinutes,
                resetsAt: item.resetsAt.map { Date(timeIntervalSince1970: $0) },
                checkedAt: Date(timeIntervalSince1970: item.checkedAt)
            ))
        }

        return UsagePayload(
            version: raw.version,
            generatedAt: Date(timeIntervalSince1970: raw.generatedAt),
            quotas: quotas
        )
    }
}

private struct RawPayload: Codable {
    var version: Int
    var generatedAt: Double
    var quotas: [RawQuota]

    init(_ payload: UsagePayload) {
        version = payload.version
        generatedAt = payload.generatedAt.timeIntervalSince1970
        quotas = payload.quotas.map(RawQuota.init)
    }
}

private struct RawQuota: Codable {
    var id: String
    var provider: String
    var label: String
    var usedPercent: Double
    var windowMinutes: Double?
    var resetsAt: Double?
    var checkedAt: Double

    private enum CodingKeys: String, CodingKey {
        case id, provider, label, usedPercent, windowMinutes, resetsAt, checkedAt
    }

    init(_ quota: UsageQuota) {
        id = quota.id
        provider = quota.provider
        label = quota.label
        usedPercent = quota.usedPercent
        windowMinutes = quota.windowMinutes
        resetsAt = quota.resetsAt?.timeIntervalSince1970
        checkedAt = quota.checkedAt.timeIntervalSince1970
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        provider = try c.decode(String.self, forKey: .provider)
        label = try c.decode(String.self, forKey: .label)
        usedPercent = try Self.number(c, .usedPercent)
        windowMinutes = try Self.optionalNumber(c, .windowMinutes)
        checkedAt = try Self.number(c, .checkedAt)
        resetsAt = try Self.optionalNumber(c, .resetsAt)
    }

    private static func optionalNumber(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) throws -> Double? {
        guard c.contains(key) else { return nil }
        if try c.decodeNil(forKey: key) { return nil }
        return try number(c, key)
    }

    private static func number(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) throws -> Double {
        if let value = try? c.decode(Double.self, forKey: key) { return value }
        if let value = try? c.decode(Int64.self, forKey: key) { return Double(value) }
        throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "Zahl erwartet")
    }
}
