import Foundation

enum TimeFormat {
    static let german = Locale(identifier: "de_DE")

    static func remaining(_ date: Date, now: Date = Date()) -> String {
        let interval = date.timeIntervalSince(now)
        if interval < 0 { return "jetzt" }
        let hours = Int(interval) / 3600
        let minutes = (Int(interval) % 3600) / 60
        let days = hours / 24
        if days > 0 {
            let rh = hours % 24
            return rh > 0 ? "\(days)d \(rh)h" : (days == 1 ? "1 Tag" : "\(days) Tage")
        } else if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        } else if minutes > 0 {
            return "\(minutes)m"
        }
        return "< 1m"
    }

    static func resetClock(_ date: Date) -> String {
        let cal = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = german
        if cal.isDateInToday(date) { formatter.dateFormat = "'Heute' HH:mm" }
        else if cal.isDateInTomorrow(date) { formatter.dateFormat = "'Morgen' HH:mm" }
        else { formatter.dateFormat = "d. MMM, HH:mm" }
        return formatter.string(from: date)
    }

    static func relativeAgo(_ date: Date, now: Date = Date()) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = german
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: now)
    }

    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = german
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func resetLine(for quota: UsageQuota, now: Date = Date()) -> String? {
        guard let reset = quota.resetsAt else { return nil }
        var text = reset > now
            ? "Zurücksetzung in \(remaining(reset, now: now)) (\(resetClock(reset)))"
            : "Reset fällig (\(resetClock(reset)))"
        if let elapsed = quota.elapsedFraction(now: now), let duration = quota.duration {
            let offset = (quota.displayPercent / 100 - elapsed) * duration
            if abs(offset) >= 60 {
                let amount = remaining(Date(timeIntervalSinceNow: abs(offset)), now: Date())
                text += " · " + (offset > 0 ? "\(amount) vor dem Tempo" : "\(amount) unter dem Tempo")
            }
        }
        return text
    }

    static func freshnessLine(for quota: UsageQuota, now: Date = Date()) -> String {
        switch quota.freshness(now: now) {
        case .fresh:
            return "Geprüft \(relativeAgo(quota.checkedAt, now: now))"
        case .aging:
            return "Aktualisiert \(relativeAgo(quota.checkedAt, now: now))"
        case .stale:
            return "Veraltet · geprüft \(relativeAgo(quota.checkedAt, now: now))"
        }
    }
}
