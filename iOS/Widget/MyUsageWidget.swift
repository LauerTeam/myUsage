import SwiftUI
import WidgetKit

struct UsageEntry: TimelineEntry {
    let date: Date
    let snapshot: CachedSnapshot?
    let quotas: [UsageQuota]
    let error: String?
    let isOffline: Bool
    let isPlaceholder: Bool
}

struct UsageTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsageEntry {
        entry(from: SampleData.snapshot, quotas: Array(SampleData.payload.quotas.prefix(3)), error: nil, offline: false, placeholder: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task {
            completion(await loadEntry())
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        Task {
            let current = await loadEntry()
            let next = Date().addingTimeInterval(15 * 60)
            completion(Timeline(entries: [current], policy: .after(next)))
        }
    }

    private func loadEntry() async -> UsageEntry {
        let result = await UsageClient.refresh()
        switch result {
        case .live(let snapshot):
            return entry(from: snapshot, quotas: SharedSelection.resolvedQuotas(from: snapshot.payload), error: nil, offline: false, placeholder: false)
        case .cached(let snapshot, let error):
            return entry(from: snapshot, quotas: SharedSelection.resolvedQuotas(from: snapshot.payload), error: error, offline: true, placeholder: false)
        case .empty(let error):
            return UsageEntry(date: Date(), snapshot: nil, quotas: [], error: error, isOffline: true, isPlaceholder: false)
        }
    }

    private func entry(from snapshot: CachedSnapshot, quotas: [UsageQuota], error: String?, offline: Bool, placeholder: Bool) -> UsageEntry {
        UsageEntry(date: Date(), snapshot: snapshot, quotas: quotas, error: error, isOffline: offline, isPlaceholder: placeholder)
    }
}

struct MyUsageWidget: Widget {
    let kind = "myusage.quotas"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: UsageTimelineProvider()) { entry in
            MyUsageWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    Color(.systemBackground)
                }
        }
        .configurationDisplayName("myUsage")
        .description("Nutzungskontingente vom Mac, inklusive Tempo und Reset.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct MyUsageWidgetBundle: WidgetBundle {
    var body: some Widget {
        MyUsageWidget()
    }
}
