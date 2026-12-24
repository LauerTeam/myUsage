import Foundation

enum SampleData {
    static let payload = UsagePayload(
        version: 1,
        generatedAt: Date(),
        quotas: [
            UsageQuota(id: "claude/5h", provider: "Claude", label: "5H", usedPercent: 22, windowMinutes: 300,
                       resetsAt: Date().addingTimeInterval(2.4 * 3600), checkedAt: Date().addingTimeInterval(-90)),
            UsageQuota(id: "claude/7d", provider: "Claude", label: "7D", usedPercent: 41, windowMinutes: 10080,
                       resetsAt: Date().addingTimeInterval(3.2 * 86400), checkedAt: Date().addingTimeInterval(-90)),
            UsageQuota(id: "codex/5h", provider: "Codex", label: "5H", usedPercent: 68, windowMinutes: 300,
                       resetsAt: Date().addingTimeInterval(1.1 * 3600), checkedAt: Date().addingTimeInterval(-8 * 60)),
            UsageQuota(id: "grok/om", provider: "Grok", label: "OM", usedPercent: 12, windowMinutes: 43200,
                       resetsAt: Date().addingTimeInterval(12 * 86400), checkedAt: Date().addingTimeInterval(-20 * 60)),
        ]
    )

    static let snapshot = CachedSnapshot(
        fetchedAt: Date(),
        sourceURL: "https://macmini.tailnet.ts.net/usage.json",
        payload: payload
    )
}
