import SwiftUI

struct QuotaCardView: View {
    let quota: UsageQuota
    let now: Date
    var compact = false

    var body: some View {
        let elapsed = quota.elapsedFraction(now: now)
        let pace = elapsed.flatMap { PaceStatus.calculate(used: quota.usedPercent, elapsed: $0) }
        let level = statusLevel(used: quota.usedPercent, elapsed: elapsed)
        let color = UsageTheme.statusColor(level)
        let expired = quota.isResetDue(now: now)
        let freshness = quota.freshness(now: now)

        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(quota.label)
                            .font(.system(size: compact ? 13 : 15, weight: .semibold, design: .rounded))
                        if expired {
                            Text("Reset fällig")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.primary.opacity(0.08)))
                        } else if freshness == .stale {
                            Text("Veraltet")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.orange.opacity(0.14)))
                        }
                    }
                    Text(quota.provider)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    if level == .moderate {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(color)
                    } else if level == .critical {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(color)
                    }
                    Text("\(Int(quota.displayPercent.rounded()))%")
                        .font(.system(size: compact ? 16 : 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(color)
                    Text("Verbraucht")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(color.opacity(0.9))
                }
            }

            UsageBarView(
                percent: quota.displayPercent,
                elapsed: elapsed,
                fill: color,
                tick: UsageTheme.paceColor(pace),
                height: compact ? 5 : 7
            )

            if let reset = TimeFormat.resetLine(for: quota, now: now) {
                Text(reset)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(TimeFormat.freshnessLine(for: quota, now: now))
                .font(.system(size: 11, weight: freshness == .fresh ? .regular : .medium))
                .foregroundStyle(freshness == .stale ? Color.orange : Color.secondary)
        }
        .padding(compact ? 12 : 14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.primary.opacity(0.03))
                )
        )
        .opacity(expired || freshness == .stale ? 0.78 : 1)
    }
}
