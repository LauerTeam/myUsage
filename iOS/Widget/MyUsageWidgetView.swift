import SwiftUI
import WidgetKit

struct MyUsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: UsageEntry

    var body: some View {
        switch family {
        case .systemMedium:
            medium
        default:
            small
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let quota = entry.quotas.first {
                widgetQuota(quota, compact: true)
            } else {
                emptyState
            }
            Spacer(minLength: 0)
            footer
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if entry.quotas.isEmpty {
                emptyState
            } else {
                ForEach(Array(entry.quotas.prefix(3))) { quota in
                    widgetQuota(quota, compact: true)
                }
            }
            Spacer(minLength: 0)
            footer
        }
    }

    private var header: some View {
        HStack {
            Text("myUsage")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            if entry.isOffline {
                Text("Offline")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
            }
        }
    }

    private var footer: some View {
        HStack {
            if let fetched = entry.snapshot?.fetchedAt {
                Text("Stand \(TimeFormat.clock(fetched))")
            } else {
                Text("Keine Daten")
            }
            Spacer()
            if let quota = entry.quotas.first, quota.freshness(now: entry.date) != .fresh {
                Text(quota.freshness(now: entry.date) == .stale ? "Veraltet" : "Älter")
                    .foregroundStyle(.orange)
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.secondary)
    }

    private var emptyState: some View {
        Text(entry.error ?? "In der App eine Tailscale-Adresse eintragen.")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func widgetQuota(_ quota: UsageQuota, compact: Bool) -> some View {
        let elapsed = quota.elapsedFraction(now: entry.date)
        let pace = elapsed.flatMap { PaceStatus.calculate(used: quota.usedPercent, elapsed: $0) }
        let level = statusLevel(used: quota.usedPercent, elapsed: elapsed)
        let color = widgetStatusColor(level)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(quota.provider) \(quota.label)")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text("\(Int(quota.displayPercent.rounded()))%")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
            }
            WidgetBar(percent: quota.displayPercent, elapsed: elapsed, fill: color, tick: widgetPaceColor(pace))
            HStack {
                if quota.isResetDue(now: entry.date) {
                    Text("Reset fällig")
                } else if let reset = quota.resetsAt {
                    Text("Reset \(TimeFormat.remaining(reset, now: entry.date))")
                }
                Spacer()
                Text(TimeFormat.freshnessLine(for: quota, now: entry.date))
                    .lineLimit(1)
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
        .opacity(quota.isResetDue(now: entry.date) || quota.freshness(now: entry.date) == .stale ? 0.75 : 1)
    }

    private func widgetStatusColor(_ level: UsageStatusLevel) -> Color {
        switch level {
        case .safe: return Color(red: 27/255, green: 140/255, blue: 70/255)
        case .moderate: return .orange
        case .critical: return .red
        }
    }

    private func widgetPaceColor(_ pace: PaceStatus?) -> Color {
        guard let pace else { return .primary }
        switch pace {
        case .comfortable: return .green
        case .onTrack: return .teal
        case .warming: return .yellow
        case .pressing: return .orange
        case .critical: return .red
        case .runaway: return .purple
        }
    }
}

private struct WidgetBar: View {
    let percent: Double
    let elapsed: Double?
    let fill: Color
    let tick: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule().fill(fill)
                    .frame(width: max(0, geo.size.width * min(max(percent, 0), 100) / 100))
            }
            .overlay(alignment: .leading) {
                if let elapsed {
                    Capsule()
                        .fill(tick)
                        .frame(width: 2.5, height: 9)
                        .offset(x: round(geo.size.width * elapsed) - 0.75)
                }
            }
        }
        .frame(height: 6)
    }
}
