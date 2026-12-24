import Foundation

struct UsagePayload: Codable, Equatable, Sendable {
    var version: Int
    var generatedAt: Date
    var quotas: [UsageQuota]
}

struct UsageQuota: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var provider: String
    var label: String
    var usedPercent: Double
    var windowMinutes: Double?
    var resetsAt: Date?
    var checkedAt: Date

    var duration: TimeInterval? {
        guard let windowMinutes, windowMinutes > 0 else { return nil }
        return windowMinutes * 60
    }

    var displayPercent: Double { min(max(usedPercent, 0), 100) }

    func elapsedFraction(now: Date = Date()) -> Double? {
        guard let reset = resetsAt, let duration, duration > 0 else { return nil }
        let fraction = 1 - reset.timeIntervalSince(now) / duration
        guard fraction >= 0, fraction <= 1 else { return nil }
        return fraction
    }

    func isResetDue(now: Date = Date()) -> Bool {
        guard let reset = resetsAt else { return false }
        return reset <= now
    }

    func freshness(now: Date = Date()) -> QuotaFreshness {
        QuotaFreshness.classify(checkedAt: checkedAt, now: now)
    }
}

enum QuotaFreshness: Equatable, Sendable {
    case fresh
    case aging
    case stale

    static let agingAfter: TimeInterval = 15 * 60
    static let staleAfter: TimeInterval = 6 * 3600

    static func classify(checkedAt: Date, now: Date = Date()) -> QuotaFreshness {
        let age = now.timeIntervalSince(checkedAt)
        if age > staleAfter { return .stale }
        if age > agingAfter { return .aging }
        return .fresh
    }
}

struct CachedSnapshot: Codable, Equatable, Sendable {
    var fetchedAt: Date
    var sourceURL: String
    var payload: UsagePayload
}

enum UsageStatusLevel: Equatable, Sendable {
    case safe, moderate, critical
}

enum PaceStatus: Int, Equatable, Sendable {
    case comfortable, onTrack, warming, pressing, critical, runaway

    static func calculate(used: Double, elapsed: Double) -> PaceStatus? {
        guard elapsed >= 0.03, elapsed < 1.0 else { return nil }
        guard used > 0 else { return .comfortable }
        switch (used / 100) / elapsed {
        case ..<0.50: return .comfortable
        case 0.50..<0.75: return .onTrack
        case 0.75..<0.90: return .warming
        case 0.90..<1.00: return .pressing
        case 1.00..<1.20: return .critical
        default: return .runaway
        }
    }
}

func statusLevel(used: Double, elapsed: Double?) -> UsageStatusLevel {
    let u = used / 100
    if let t = elapsed, t >= 0.15, t < 1.0, u > 0 {
        let projected = u / t
        switch projected {
        case ..<0.70: return .safe
        case 0.70..<0.90: return .moderate
        default: return .critical
        }
    }
    switch used {
    case ..<70: return .safe
    case 70..<90: return .moderate
    default: return .critical
    }
}
