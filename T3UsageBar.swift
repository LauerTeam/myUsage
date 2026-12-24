// T3 Usage – Menüleisten-App für die Nutzungslimits aus T3 Code.
// Liest ~/.t3/caches/*.json (Feld "usageLimits"), die T3 Code laufend aktualisiert.
//
// Gestaltung (Popover, Karten, Farben, Tempo-Logik, Menüleisten-Stile) nach
// Claude Usage Tracker von Hamed Elfayome und Mitwirkenden (MIT-Lizenz):
// https://github.com/hamed-elfayome/Claude-Usage-Tracker
import SwiftUI
import AppKit
import Combine
import ServiceManagement

// MARK: - Datenmodell

struct UsageWindow: Identifiable {
    let id: String
    let kind: String
    let label: String
    let usedPercent: Double
    let resetsAt: Date?
    let durationMins: Double?

    var duration: TimeInterval? { durationMins.map { $0 * 60 } }

    /// Vergangener Anteil des Zeitfensters (0…1), nil wenn unbekannt oder vorbei.
    func elapsedFraction(now: Date = Date()) -> Double? {
        guard let r = resetsAt, let d = duration, d > 0 else { return nil }
        let f = 1 - r.timeIntervalSince(now) / d
        guard f >= 0, f <= 1 else { return nil }
        return f
    }
}

struct Provider: Identifiable {
    let id: String          // Dateiname ohne .json
    let name: String
    let plan: String?
    let checkedAt: Date?
    let windows: [UsageWindow]
    let resetCredits: Int?
    let creditsExpire: Date?

    var isStale: Bool {
        guard let c = checkedAt else { return true }
        return Date().timeIntervalSince(c) > 6 * 3600
    }

    /// Kurzname für die Menüleiste, z. B. "Claude", "Codex API".
    var shortName: String {
        let n = name.lowercased(), i = id.lowercased()
        var base: String
        if n.contains("grok") { base = "Grok" }
        else if n.contains("antigravity") || i.contains("antigravity") { base = "AG" }
        else if n.contains("anthropic") || i.contains("claude") { base = "Claude" }
        else if n.contains("openai") || i.contains("codex") { base = "Codex" }
        else if n.contains("cursor") { base = "Cursor" }
        else { base = String(name.split(separator: " ").first ?? Substring(name)).prefix(8).description }
        if i.hasSuffix("_api") { base += " API" }
        return base
    }

    var symbol: String {
        switch shortName.split(separator: " ").first ?? "" {
        case "Claude": return "asterisk"
        case "Codex": return "hexagon"
        case "AG": return "sparkles"
        case "Grok": return "bolt.horizontal"
        default: return "circle.grid.2x2"
        }
    }

    func key(_ w: UsageWindow) -> String { "\(id)/\(w.id)" }
}

/// Kurzlabel eines Fensters: 5H, 7D, 30D bzw. Initialen ("Other Models" → OM).
func windowShort(_ w: UsageWindow) -> String {
    let generic = ["Session", "Weekly", "Monthly", "Overall", "Daily"]
    if !generic.contains(w.label), !w.label.isEmpty {
        let words = w.label.split(separator: " ")
        return words.count == 1 ? String(words[0].prefix(1)).uppercased()
            : String(words.prefix(3).compactMap { $0.first }).uppercased()
    }
    switch w.kind {
    case "session": return "5H"
    case "weekly": return "7D"
    case "monthly": return "30D"
    case "daily": return "1D"
    default:
        if let m = w.durationMins { return m >= 1440 ? "\(Int(m / 1440))D" : "\(Int(m / 60))H" }
        return "?"
    }
}

// MARK: - Status & Tempo (wie Claude Usage Tracker)

enum UsageStatusLevel { case safe, moderate, critical }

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

enum PaceStatus: Int {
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

    var swiftUIColor: Color {
        switch self {
        case .comfortable: return .green
        case .onTrack: return .teal
        case .warming: return .yellow
        case .pressing: return .orange
        case .critical: return .red
        case .runaway: return .purple
        }
    }

    var nsColor: NSColor {
        switch self {
        case .comfortable: return .systemGreen
        case .onTrack: return .systemTeal
        case .warming: return .systemYellow
        case .pressing: return .systemOrange
        case .critical: return .systemRed
        case .runaway: return .systemPurple
        }
    }
}

extension NSColor {
    static let adaptiveGreen = NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 60/255, green: 199/255, blue: 95/255, alpha: 1)
            : NSColor(red: 27/255, green: 107/255, blue: 52/255, alpha: 1)
    }
    static let menuBarForeground = NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black
    }
}
extension Color { static let adaptiveGreen = Color(nsColor: .adaptiveGreen) }

// MARK: - Zeitformate

func timeRemainingString(_ date: Date, now: Date = Date()) -> String {
    let interval = date.timeIntervalSince(now)
    if interval < 0 { return "jetzt" }
    let hours = Int(interval) / 3600, minutes = (Int(interval) % 3600) / 60, days = hours / 24
    if days > 0 {
        let rh = hours % 24
        return rh > 0 ? "\(days)d \(rh)h" : (days == 1 ? "1 Tag" : "\(days) Tage")
    } else if hours > 0 {
        return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
    } else if minutes > 0 { return "\(minutes)m" }
    return "< 1m"
}

func resetTimeString(_ date: Date) -> String {
    let cal = Calendar.current
    let f = DateFormatter()
    f.locale = Locale(identifier: "de_DE")
    if cal.isDateInToday(date) { f.dateFormat = "'Heute' HH:mm" }
    else if cal.isDateInTomorrow(date) { f.dateFormat = "'Morgen' HH:mm" }
    else { f.dateFormat = "d. MMM, HH:mm" }
    return f.string(from: date)
}

func relativeAgo(_ date: Date) -> String {
    let f = RelativeDateTimeFormatter()
    f.locale = Locale(identifier: "de_DE")
    f.unitsStyle = .short
    return f.localizedString(for: date, relativeTo: Date())
}

// MARK: - Laden

final class UsageStore: ObservableObject {
    @Published var providers: [Provider] = []
    @Published var now = Date()
    private var timer: Timer?
    private let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".t3/caches")

    init() {
        reload()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.reload() }
    }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain = ISO8601DateFormatter()
    static func date(_ any: Any?) -> Date? {
        guard let s = any as? String else { return nil }
        return iso.date(from: s) ?? isoPlain.date(from: s)
    }

    static func cleanName(_ s: String) -> String {
        var n = s
        for p in ["JJL ./. ", "JJL ./.", "JJL "] where n.hasPrefix(p) { n = String(n.dropFirst(p.count)) }
        return n.trimmingCharacters(in: .whitespaces)
    }

    func reload() {
        now = Date()
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        var result: [Provider] = []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (obj["enabled"] as? Bool) != false,
                  let usage = obj["usageLimits"] as? [String: Any],
                  let wins = usage["windows"] as? [[String: Any]], !wins.isEmpty else { continue }
            let windows: [UsageWindow] = wins.compactMap { w in
                guard let used = (w["usedPercent"] as? NSNumber)?.doubleValue else { return nil }
                return UsageWindow(
                    id: (w["id"] as? String) ?? UUID().uuidString,
                    kind: (w["kind"] as? String) ?? "",
                    label: (w["label"] as? String) ?? "",
                    usedPercent: used,
                    resetsAt: Self.date(w["resetsAt"]),
                    durationMins: (w["windowDurationMins"] as? NSNumber)?.doubleValue)
            }
            guard !windows.isEmpty else { continue }
            let auth = obj["auth"] as? [String: Any]
            let credits = usage["resetCredits"] as? [String: Any]
            result.append(Provider(
                id: url.deletingPathExtension().lastPathComponent,
                name: Self.cleanName((obj["displayName"] as? String) ?? url.deletingPathExtension().lastPathComponent),
                plan: auth?["label"] as? String,
                checkedAt: Self.date(usage["checkedAt"]),
                windows: windows,
                resetCredits: (credits?["availableCount"] as? NSNumber)?.intValue,
                creditsExpire: Self.date(credits?["nextExpiresAt"])))
        }
        providers = result.sorted { a, b in
            if a.isStale != b.isStale { return !a.isStale }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    func lookup(_ key: String) -> (Provider, UsageWindow)? {
        for p in providers { for w in p.windows where p.key(w) == key { return (p, w) } }
        return nil
    }
}

// MARK: - Einstellungen

enum IconStyle: String, CaseIterable, Identifiable {
    case battery, progressBar, percentage, ring, compact
    var id: String { rawValue }
    var title: String {
        switch self {
        case .battery: return "Batterie"
        case .progressBar: return "Balken"
        case .percentage: return "Prozent"
        case .ring: return "Ring"
        case .compact: return "Punkt"
        }
    }
}

final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard
    @Published var menuQuotas: [String] { didSet { d.set(menuQuotas, forKey: "menuQuotas") } }
    @Published var style: IconStyle { didSet { d.set(style.rawValue, forKey: "iconStyle") } }
    @Published var monochrome: Bool { didSet { d.set(monochrome, forKey: "monochrome") } }
    @Published var showLabel: Bool { didSet { d.set(showLabel, forKey: "showLabel") } }
    @Published var paceColors: Bool { didSet { d.set(paceColors, forKey: "paceColors") } }
    @Published var showStale: Bool { didSet { d.set(showStale, forKey: "showStale") } }
    @Published var showInDock: Bool { didSet { d.set(showInDock, forKey: "showInDock") } }

    init() {
        menuQuotas = d.stringArray(forKey: "menuQuotas") ?? ["claudeAgent/five_hour"]
        style = IconStyle(rawValue: d.string(forKey: "iconStyle") ?? "") ?? .battery
        monochrome = d.object(forKey: "monochrome") as? Bool ?? false
        showLabel = d.object(forKey: "showLabel") as? Bool ?? true
        paceColors = d.object(forKey: "paceColors") as? Bool ?? true
        showStale = d.object(forKey: "showStale") as? Bool ?? false
        showInDock = d.object(forKey: "showInDock") as? Bool ?? true
    }

    func toggle(_ key: String, _ on: Bool) {
        if on { if !menuQuotas.contains(key) { menuQuotas.append(key) } }
        else { menuQuotas.removeAll { $0 == key } }
    }
}

final class PopoverState: ObservableObject {
    @Published var primaryId: String?
    @Published var contentHeight: CGFloat = 300
}

// MARK: - Menüleisten-Symbole (Stile wie Claude Usage Tracker)

struct QuotaSample {
    let label: String
    let percent: Double
    let level: UsageStatusLevel
    let elapsed: Double?
    let pace: PaceStatus?

    init(provider: Provider, window w: UsageWindow) {
        label = "\(provider.shortName) \(windowShort(w))"
        percent = w.usedPercent
        let e = w.elapsedFraction()
        elapsed = e
        level = statusLevel(used: w.usedPercent, elapsed: e)
        pace = e.flatMap { PaceStatus.calculate(used: w.usedPercent, elapsed: $0) }
    }
}

enum MenuBarRenderer {
    struct Options { var style: IconStyle; var monochrome: Bool; var showLabel: Bool; var paceColors: Bool }

    static func levelColor(_ l: UsageStatusLevel) -> NSColor {
        switch l { case .safe: return .systemGreen; case .moderate: return .systemOrange; case .critical: return .systemRed }
    }

    static func image(_ s: QuotaSample, _ o: Options) -> NSImage {
        let fg = NSColor.menuBarForeground
        let fill = o.monochrome ? fg : levelColor(s.level)
        let pct = min(max(s.percent, 0), 100) / 100
        let tickColor: NSColor = (o.paceColors ? s.pace?.nsColor : nil) ?? fg

        func tick(_ p: NSBezierPath) { tickColor.setStroke(); p.lineWidth = 2; p.lineCapStyle = .round; p.stroke() }

        switch o.style {
        case .battery:
            let text = (o.showLabel ? s.label : "\(Int(s.percent))%") as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9, weight: .medium)]
            let w = max(42, ceil(text.size(withAttributes: attrs).width) + 4), h: CGFloat = 28, barH: CGFloat = 10
            return NSImage(size: NSSize(width: w, height: h), flipped: false) { _ in
                let barY = h - barH - 4, barW = w - 2, pad: CGFloat = 2
                let c = NSBezierPath(roundedRect: NSRect(x: 1, y: barY, width: barW, height: barH), xRadius: 2.5, yRadius: 2.5)
                fg.withAlphaComponent(0.5).setStroke(); c.lineWidth = 1.2; c.stroke()
                let fw = (barW - pad * 2) * pct
                if fw > 1 {
                    fill.setFill()
                    NSBezierPath(roundedRect: NSRect(x: 1 + pad, y: barY + pad, width: fw, height: barH - pad * 2), xRadius: 1.5, yRadius: 1.5).fill()
                }
                if let e = s.elapsed {
                    let x = round(1 + pad + (barW - pad * 2) * e)
                    let p = NSBezierPath(); p.move(to: NSPoint(x: x, y: barY)); p.line(to: NSPoint(x: x, y: barY + barH)); tick(p)
                }
                var a = attrs; a[.foregroundColor] = fg.withAlphaComponent(0.85)
                let ts = text.size(withAttributes: a)
                text.draw(at: NSPoint(x: (w - ts.width) / 2, y: 2), withAttributes: a)
                return true
            }

        case .progressBar:
            let label = s.label as NSString
            let la: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .semibold)]
            let lw = o.showLabel ? ceil(label.size(withAttributes: la).width) : 0
            let sp: CGFloat = o.showLabel ? 3 : 0, barW: CGFloat = 40, h: CGFloat = 18
            return NSImage(size: NSSize(width: lw + sp + barW + 2, height: h), flipped: false) { _ in
                var x: CGFloat = 1
                if o.showLabel {
                    var a = la; a[.foregroundColor] = fg.withAlphaComponent(0.9)
                    let ls = label.size(withAttributes: a)
                    label.draw(at: NSPoint(x: x, y: (h - ls.height) / 2), withAttributes: a)
                    x += lw + sp
                }
                let bh: CGFloat = 9, by = (h - bh) / 2
                fg.withAlphaComponent(0.2).setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: by, width: barW, height: bh), xRadius: 4, yRadius: 4).fill()
                let fw = barW * pct
                if fw > 1 {
                    fill.setFill()
                    NSBezierPath(roundedRect: NSRect(x: x, y: by, width: fw, height: bh), xRadius: 4, yRadius: 4).fill()
                }
                if let e = s.elapsed {
                    let tx = round(x + barW * e)
                    let p = NSBezierPath(); p.move(to: NSPoint(x: tx, y: by)); p.line(to: NSPoint(x: tx, y: by + bh)); tick(p)
                }
                return true
            }

        case .percentage:
            let text = (o.showLabel ? "\(s.label) \(Int(s.percent))%" : "\(Int(s.percent))%") as NSString
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: fill]
            let ts = text.size(withAttributes: a)
            let dot = o.paceColors && s.pace != nil
            return NSImage(size: NSSize(width: ceil(ts.width) + 2 + (dot ? 8 : 0), height: 18), flipped: false) { _ in
                text.draw(at: NSPoint(x: 2, y: (18 - ts.height) / 2), withAttributes: a)
                if dot, let pace = s.pace {
                    pace.nsColor.setFill()
                    NSBezierPath(ovalIn: NSRect(x: 2 + ts.width + 2, y: 7, width: 4, height: 4)).fill()
                }
                return true
            }

        case .ring:
            let label = s.label as NSString
            let la: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9, weight: .medium)]
            let lw = o.showLabel ? ceil(label.size(withAttributes: la).width) + 3 : 0
            let size: CGFloat = 22
            return NSImage(size: NSSize(width: lw + size + 1, height: size), flipped: false) { _ in
                if o.showLabel {
                    var a = la; a[.foregroundColor] = fg.withAlphaComponent(0.85)
                    let ls = label.size(withAttributes: a)
                    label.draw(at: NSPoint(x: 1, y: (size - ls.height) / 2), withAttributes: a)
                }
                let center = NSPoint(x: lw + 1 + size / 2, y: size / 2), r = (size - 4) / 2
                let bg = NSBezierPath()
                bg.appendArc(withCenter: center, radius: r, startAngle: 0, endAngle: 360, clockwise: false)
                fg.withAlphaComponent(0.15).setStroke(); bg.lineWidth = 3; bg.stroke()
                if pct > 0 {
                    let arc = NSBezierPath()
                    arc.appendArc(withCenter: center, radius: r, startAngle: 90, endAngle: 90 - 360 * pct, clockwise: true)
                    fill.setStroke(); arc.lineWidth = 3; arc.lineCapStyle = .round; arc.stroke()
                }
                if let e = s.elapsed {
                    let ang = (90 - 360 * e) * .pi / 180
                    let p = NSBezierPath()
                    p.move(to: NSPoint(x: center.x + (r - 2) * cos(ang), y: center.y + (r - 2) * sin(ang)))
                    p.line(to: NSPoint(x: center.x + (r + 2) * cos(ang), y: center.y + (r + 2) * sin(ang)))
                    tick(p)
                }
                let v = "\(Int(s.percent))" as NSString
                let va: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: v.length > 2 ? 7 : 8.5, weight: .bold),
                    .foregroundColor: fg]
                let vs = v.size(withAttributes: va)
                v.draw(at: NSPoint(x: center.x - vs.width / 2, y: center.y - vs.height / 2), withAttributes: va)
                return true
            }

        case .compact:
            let prefix = "\(s.label):" as NSString
            let pa: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9, weight: .medium)]
            let pw = o.showLabel ? ceil(prefix.size(withAttributes: pa).width) + 1 : 0
            let dot = o.paceColors && s.pace != nil
            let h: CGFloat = 18
            return NSImage(size: NSSize(width: pw + 8 + (dot ? 6 : 0) + 1, height: h), flipped: false) { _ in
                var x: CGFloat = 1
                if o.showLabel {
                    var a = pa; a[.foregroundColor] = fg.withAlphaComponent(0.85)
                    let ps = prefix.size(withAttributes: a)
                    prefix.draw(at: NSPoint(x: x, y: (h - ps.height) / 2), withAttributes: a)
                    x += pw
                }
                fill.setFill()
                NSBezierPath(ovalIn: NSRect(x: x, y: (h - 8) / 2, width: 8, height: 8)).fill()
                if dot, let pace = s.pace {
                    pace.nsColor.setFill()
                    NSBezierPath(ovalIn: NSRect(x: x + 10, y: (h - 4) / 2, width: 4, height: 4)).fill()
                }
                return true
            }
        }
    }

    /// Symbol, wenn kein Kontingent für die Menüleiste gewählt ist.
    static func logo() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let c = NSPoint(x: 9, y: 9)
            for (r, f) in [(7.0, 0.72), (3.6, 0.45)] as [(CGFloat, CGFloat)] {
                let bg = NSBezierPath()
                bg.appendArc(withCenter: c, radius: r, startAngle: 0, endAngle: 360)
                NSColor.black.withAlphaComponent(0.3).setStroke(); bg.lineWidth = 2.2; bg.stroke()
                let a = NSBezierPath()
                a.appendArc(withCenter: c, radius: r, startAngle: 90, endAngle: 90 - 360 * f, clockwise: true)
                NSColor.black.setStroke(); a.lineWidth = 2.2; a.lineCapStyle = .round; a.stroke()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

// MARK: - Popover-Bausteine (1:1 nach Claude Usage Tracker)

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct PopoverDivider: View {
    var body: some View { Divider().padding(.horizontal, 16) }
}

final class HoverModel: ObservableObject { @Published var hovered = false }

struct HeaderIconButton: View {
    let icon: String
    let label: String
    var fontSize: CGFloat = 10.5
    var active = false
    let action: () -> Void
    @StateObject private var hover = HoverModel()

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: fontSize, weight: .medium))
                .imageScale(.medium)
                .foregroundColor(hover.hovered || active ? .primary : .secondary)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 5)
                    .fill(hover.hovered || active ? Color.primary.opacity(0.08) : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .onHover { h in withAnimation(.easeInOut(duration: 0.15)) { hover.hovered = h } }
    }
}

struct UsageLevelSymbol: View {
    let level: UsageStatusLevel
    let color: Color
    var body: some View {
        switch level {
        case .safe: EmptyView()
        case .moderate: Image(systemName: "exclamationmark.circle.fill").font(.system(size: 9, weight: .semibold)).foregroundColor(color)
        case .critical: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9, weight: .semibold)).foregroundColor(color)
        }
    }
}

struct UsageRow: View {
    let window: UsageWindow
    let siblings: [UsageWindow]
    let now: Date

    var title: String {
        switch (window.kind, window.label) {
        case ("session", _), (_, "Session"): return "Sitzungsnutzung"
        case (_, "Weekly"): return "Alle Modelle"
        case (_, "Monthly"), (_, "Overall"): return "Gesamt"
        default: return window.label
        }
    }
    var tag: String? {
        switch window.kind {
        case "weekly": return "Woche"
        case "monthly": return "Monat"
        case "daily": return "Tag"
        default: return nil
        }
    }
    var subtitle: String? {
        guard window.kind == "session" || window.label == "Session" else { return nil }
        let h = Int((window.durationMins ?? 300) / 60)
        return "\(h)-Stunden-Gleitfenster"
    }

    var body: some View {
        let used = window.usedPercent
        let elapsed = window.elapsedFraction(now: now)
        let pace = elapsed.flatMap { PaceStatus.calculate(used: used, elapsed: $0) }
        let level = statusLevel(used: used, elapsed: elapsed)
        let color: Color = level == .safe ? .adaptiveGreen : (level == .moderate ? .orange : .red)
        let markerColor = pace?.swiftUIColor ?? Color(nsColor: .labelColor)

        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(title).font(.system(size: 13, weight: .medium)).foregroundColor(.primary)
                            .lineLimit(1).truncationMode(.tail)
                        if let tag {
                            Text(tag)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(.secondary)
                                .fixedSize()
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.08)))
                        }
                    }
                    if let subtitle {
                        Text(subtitle).font(.system(size: 10)).foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    UsageLevelSymbol(level: level, color: color)
                    (Text("\(Int(used))%").font(.system(size: 13, weight: .semibold, design: .rounded))
                     + Text(" Verbraucht").font(.system(size: 10, weight: .medium)))
                        .foregroundColor(color)
                        .lineLimit(1)
                        .fixedSize()
                }
                .layoutPriority(1)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2.5).fill(Color.primary.opacity(0.08))
                    RoundedRectangle(cornerRadius: 2.5).fill(color)
                        .frame(width: geo.size.width * min(used / 100, 1))
                }
                .overlay(alignment: .leading) {
                    if let e = elapsed {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(markerColor)
                            .frame(width: 2.5, height: 8)
                            .offset(x: round(geo.size.width * e) - 0.75)
                    }
                }
            }
            .frame(height: 4)

            if let reset = window.resetsAt {
                Text(resetText(reset, elapsed: elapsed))
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
    }

    func resetText(_ reset: Date, elapsed: Double?) -> String {
        var s = reset > now
            ? "Zurücksetzung in \(timeRemainingString(reset, now: now)) (\(resetTimeString(reset)))"
            : "Zurückgesetzt \(resetTimeString(reset))"
        if let e = elapsed, let d = window.duration {
            let offset = (min(max(window.usedPercent, 0), 100) / 100 - e) * d
            if abs(offset) >= 60 {
                let amount = timeRemainingString(Date(timeIntervalSinceNow: abs(offset)))
                s += " · " + (offset > 0 ? "\(amount) vor dem Tempo" : "\(amount) unter dem Tempo")
            }
        }
        return s
    }
}

struct CreditsRow: View {
    let count: Int
    let expires: Date?
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Reset-Guthaben").font(.system(size: 13, weight: .medium)).foregroundColor(.primary)
                if let expires {
                    Text("Verfällt \(resetTimeString(expires))").font(.system(size: 10)).foregroundColor(.secondary)
                }
            }
            Spacer()
            Text("\(count) verfügbar")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundColor(.adaptiveGreen)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
    }
}

struct ProviderDashboard: View {
    let provider: Provider
    let now: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(provider.windows) { UsageRow(window: $0, siblings: provider.windows, now: now) }
            if let n = provider.resetCredits, n > 0 { CreditsRow(count: n, expires: provider.creditsExpire) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

// MARK: - Popover

struct HeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct PopoverRoot: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var ui: PopoverState
    var snapshot = false
    var onSettings: () -> Void = {}

    var visible: [Provider] { store.providers.filter { settings.showStale || !$0.isStale } }

    var primary: Provider? {
        if let id = ui.primaryId, let p = visible.first(where: { $0.id == id }) { return p }
        for key in settings.menuQuotas {
            if let p = visible.first(where: { key.hasPrefix($0.id + "/") }) { return p }
        }
        return visible.first
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            PopoverDivider()
            if snapshot {
                content
            } else {
                ScrollView {
                    content.background(GeometryReader { g in Color.clear.preference(key: HeightKey.self, value: g.size.height) })
                }
                .frame(height: min(max(ui.contentHeight, 60), (NSScreen.main?.visibleFrame.height ?? 900) - 140))
            }
        }
        .frame(width: 280)
        .background(snapshot ? AnyView(Color(white: 0.12)) : AnyView(VisualEffectBackground()))
        .onPreferenceChange(HeightKey.self) { ui.contentHeight = $0 }
    }

    // Kopf: Anbieter-Zeile, Umschalter, Statuszeile, Knöpfe
    var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: primary?.symbol ?? "gauge.with.dots.needle.67percent").font(.system(size: 9, weight: .semibold))
                    Text(primary?.shortName ?? "T3 Usage").font(.system(size: 10, weight: .semibold))
                }
                .foregroundColor(.secondary)

                Menu {
                        ForEach(visible) { p in Button(p.name) { ui.primaryId = p.id } }
                    } label: {
                        HStack(spacing: 3) {
                            Text(primary?.name ?? "Keine Daten").font(.system(size: 13, weight: .bold)).foregroundColor(.primary)
                            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundColor(.secondary)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()

                statusLine
            }
            Spacer()
            HStack(spacing: 2) {
                HeaderIconButton(icon: "arrow.clockwise", label: "Neu laden") { store.reload() }
                HeaderIconButton(icon: "gearshape.fill", label: "Einstellungen (⌘,)", fontSize: 12) { onSettings() }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    var statusLine: some View {
        let newest = store.providers.compactMap(\.checkedAt).max()
        let age = newest.map { store.now.timeIntervalSince($0) } ?? .infinity
        let (color, text): (Color, String) = {
            if age < 15 * 60 { return (.adaptiveGreen, "T3 Code liefert Daten") }
            if age < 6 * 3600, let n = newest { return (.yellow, "Letzte Daten \(relativeAgo(n))") }
            return (.red, "Keine aktuellen Daten – läuft T3 Code?")
        }()
        return HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.system(size: 9, weight: .medium)).foregroundColor(.secondary)
        }
    }

    @ViewBuilder var content: some View {
            VStack(alignment: .leading, spacing: 0) {
                if let p = primary {
                    ProviderDashboard(provider: p, now: store.now)
                    staleNote(p)
                    ForEach(visible.filter { $0.id != p.id }) { o in
                        VStack(alignment: .leading, spacing: 4) {
                            PopoverDivider()
                            HStack(spacing: 6) {
                                Image(systemName: o.symbol).font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary)
                                Text(o.shortName).font(.system(size: 11, weight: .semibold)).foregroundColor(.secondary)
                                Text(o.name).font(.system(size: 11, weight: .bold)).foregroundColor(.primary).lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .padding(.top, 6)
                            ProviderDashboard(provider: o, now: store.now)
                            staleNote(o)
                        }
                    }
                } else {
                    Text("Keine Nutzungsdaten gefunden. T3 Code muss auf diesem Mac laufen.")
                        .font(.system(size: 11)).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14).padding(.vertical, 12)
                }
            }
            .padding(.bottom, 8)
    }

    @ViewBuilder func staleNote(_ p: Provider) -> some View {
        if let c = p.checkedAt, store.now.timeIntervalSince(c) > 15 * 60 {
            Text("Aktualisiert \(relativeAgo(c))")
                .font(.system(size: 9)).foregroundColor(.secondary)
                .padding(.horizontal, 14).padding(.bottom, 4)
        }
    }
}

// MARK: - Einstellungsfenster (⌘,)

final class SettingsWindowState: ObservableObject { @Published var tab = "general" }

func sectionTitle(_ s: String) -> some View {
    Text(s.uppercased()).font(.system(size: 9, weight: .semibold)).foregroundColor(.secondary).padding(.top, 4)
}

func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 8) { c() }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
}

func toggleRow(_ title: String, _ subtitle: String? = nil, _ on: Binding<Bool>) -> some View {
    HStack {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 12))
            if let subtitle { Text(subtitle).font(.system(size: 10)).foregroundColor(.secondary) }
        }
        Spacer()
        Toggle("", isOn: on).toggleStyle(.switch).controlSize(.mini).labelsHidden()
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("App")
            card {
                toggleRow("Im Dock anzeigen", "Ein Klick auf das Dock-Symbol öffnet die Übersicht.", $settings.showInDock)
                toggleRow("Bei Anmeldung starten", nil, Binding(
                    get: { SMAppService.mainApp.status == .enabled },
                    set: { on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        settings.objectWillChange.send()
                    }))
            }
            sectionTitle("Daten")
            card {
                toggleRow("Veraltete Anbieter zeigen", "Anbieter, deren Daten älter als 6 Stunden sind", $settings.showStale)
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Quelle").font(.system(size: 12))
                        Text("~/.t3/caches · alle 30 Sekunden neu gelesen").font(.system(size: 10)).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Im Finder zeigen") {
                        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".t3/caches")
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .controlSize(.small)
                }
            }
        }
    }
}

struct MenuBarSettingsView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings

    var sample: QuotaSample? {
        let key = settings.menuQuotas.first ?? "claudeAgent/five_hour"
        if let (p, w) = store.lookup(key) ?? store.providers.first.flatMap({ p in p.windows.first.map { (p, $0) } }) {
            return QuotaSample(provider: p, window: w)
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Kontingente")
            Text("Jedes eingeschaltete Kontingent bekommt ein eigenes Symbol in der Menüleiste. Mit gedrückter ⌘-Taste lassen sie sich verschieben.")
                .font(.system(size: 10)).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(store.providers.filter { settings.showStale || !$0.isStale }) { p in
                card {
                    HStack(spacing: 5) {
                        Image(systemName: p.symbol).font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary)
                        Text(p.name).font(.system(size: 11, weight: .bold))
                    }
                    ForEach(p.windows) { w in
                        let key = p.key(w)
                        HStack {
                            Text(windowShort(w)).font(.system(size: 9, weight: .semibold, design: .rounded))
                                .foregroundColor(.secondary).frame(width: 26, alignment: .leading)
                            Text(UsageRow(window: w, siblings: p.windows, now: store.now).title).font(.system(size: 12))
                            Spacer()
                            Text("\(Int(w.usedPercent))%").font(.system(size: 11, design: .rounded)).foregroundColor(.secondary)
                            Toggle("", isOn: Binding(get: { settings.menuQuotas.contains(key) },
                                                     set: { settings.toggle(key, $0) }))
                                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                        }
                    }
                }
            }

            sectionTitle("Darstellung")
            card {
                Text("Stil").font(.system(size: 12))
                HStack(spacing: 4) {
                    ForEach(IconStyle.allCases) { st in
                        Button { settings.style = st } label: {
                            VStack(spacing: 3) {
                                Group {
                                    if let s = sample {
                                        Image(nsImage: MenuBarRenderer.image(s, .init(style: st, monochrome: settings.monochrome,
                                                                                         showLabel: false, paceColors: settings.paceColors)))
                                            .resizable().scaledToFit()
                                    }
                                }
                                .frame(height: 18)
                                Text(st.title).font(.system(size: 8.5, weight: .medium)).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(settings.style == st ? 0.1 : 0.03)))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(settings.style == st ? Color.accentColor : .clear, lineWidth: 1))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                toggleRow("Beschriftung anzeigen", "z. B. „Claude 5H“", $settings.showLabel)
                toggleRow("Farbig", "sonst einfarbig wie die Systemsymbole",
                          Binding(get: { !settings.monochrome }, set: { settings.monochrome = !$0 }))
                toggleRow("Tempo-Farben für die Markierung", "grün → türkis → gelb → orange → rot → lila", $settings.paceColors)
            }
        }
    }
}

struct AboutView: View {
    @ObservedObject var updater: Updater

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                .resizable().frame(width: 88, height: 88)
            Text("T3 Usage").font(.system(size: 20, weight: .bold))
            Text("Version \(updater.current)").font(.system(size: 11)).foregroundColor(.secondary)
            Text("Die Nutzungslimits aus T3 Code in der Menüleiste.")
                .font(.system(size: 11)).foregroundColor(.secondary)
                .padding(.bottom, 6)

            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("Credits")
                card {
                    HStack {
                        Text("Entwickelt von").font(.system(size: 12)).foregroundColor(.secondary)
                        Text("JJL").font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Link(destination: URL(string: "https://github.com/LauerTeam/myUsage")!) {
                            Label("GitHub", systemImage: "arrow.up.right.square").font(.system(size: 12))
                        }
                    }
                    HStack(spacing: 4) {
                        Text("Design nach").font(.system(size: 10)).foregroundColor(.secondary)
                        Link("Claude Usage Tracker", destination: URL(string: "https://github.com/hamed-elfayome/Claude-Usage-Tracker")!)
                            .font(.system(size: 10))
                        Text("(MIT-Lizenz)").font(.system(size: 10)).foregroundColor(.secondary)
                    }
                }
                sectionTitle("Updates")
                card { UpdateRow(updater: updater) }
            }
        }
    }
}

struct UpdateRow: View {
    @ObservedObject var updater: Updater

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(updater.title).font(.system(size: 12))
                if let d = updater.detail {
                    Text(d).font(.system(size: 10)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            switch updater.state {
            case .checking, .installing:
                ProgressView().controlSize(.small)
            case .available(let v):
                Button("Installieren") { updater.install(v) }.controlSize(.small)
            case .noGH, .failed:
                Button("Release-Seite") { NSWorkspace.shared.open(Updater.releasesURL) }.controlSize(.small)
            case .idle, .upToDate:
                Button("Nach Updates suchen") { updater.check() }.controlSize(.small)
            }
        }
    }
}

struct SettingsWindowView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: Updater
    @ObservedObject var state: SettingsWindowState

    var body: some View {
        TabView(selection: $state.tab) {
            ScrollView { GeneralSettingsView(settings: settings).padding(16) }
                .tabItem { Label("Allgemein", systemImage: "gearshape") }.tag("general")
            ScrollView { MenuBarSettingsView(store: store, settings: settings).padding(16) }
                .tabItem { Label("Menüleiste", systemImage: "menubar.rectangle") }.tag("menubar")
            ScrollView { AboutView(updater: updater).padding(16) }
                .tabItem { Label("Über", systemImage: "info.circle") }.tag("about")
        }
        .frame(width: 440, height: 580)
    }
}

// MARK: - Updates über GitHub Releases (privates Repo → angemeldete gh-CLI)

final class Updater: ObservableObject {
    enum State: Equatable { case idle, checking, upToDate, available(String), installing, failed(String), noGH }
    @Published var state: State = .idle

    static let repo = "LauerTeam/myUsage"
    static let releasesURL = URL(string: "https://github.com/LauerTeam/myUsage/releases/latest")!

    var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev" }

    var title: String {
        switch state {
        case .idle: return "Installiert: Version \(current)"
        case .checking: return "Suche nach Updates …"
        case .upToDate: return "T3 Usage ist aktuell (\(current))"
        case .available(let v): return "Version \(v) ist verfügbar"
        case .installing: return "Update wird installiert …"
        case .failed(let m): return "Fehler: \(m)"
        case .noGH: return "GitHub-CLI (gh) nicht gefunden"
        }
    }

    var detail: String? {
        switch state {
        case .available: return "Lädt das Release über gh, ersetzt die App und startet sie neu."
        case .noGH: return "Das Repo ist privat. Automatische Updates brauchen die angemeldete gh-CLI, sonst die Release-Seite im Browser."
        case .failed: return "Du kannst das Update auch über die Release-Seite laden."
        default: return nil
        }
    }

    static func ghPath() -> String? {
        let home = NSHomeDirectory()
        return ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "\(home)/.local/bin/gh", "\(home)/bin/gh", "/usr/bin/gh"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    @discardableResult
    static func run(_ exe: String, _ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }, pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private func set(_ s: State) { DispatchQueue.main.async { self.state = s } }

    func check() {
        state = .checking
        DispatchQueue.global(qos: .userInitiated).async {
            guard let gh = Self.ghPath() else { return self.set(.noGH) }
            let (code, out) = Self.run(gh, ["api", "repos/\(Self.repo)/releases/latest", "--jq", ".tag_name"])
            guard code == 0, out.hasPrefix("v") else {
                return self.set(.failed(out.split(separator: "\n").first.map(String.init) ?? "gh-Fehler"))
            }
            let v = String(out.dropFirst())
            self.set(Self.isNewer(v, than: self.current) ? .available(v) : .upToDate)
        }
    }

    func install(_ v: String) {
        state = .installing
        DispatchQueue.global(qos: .userInitiated).async {
            do { try self.performInstall(v) } catch { self.set(.failed(error.localizedDescription)) }
        }
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ s: String) { errorDescription = s }
    }

    func performInstall(_ v: String, relaunch: Bool = true) throws {
        guard let gh = Self.ghPath() else { throw Failure("gh nicht gefunden") }
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("t3usage-update-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        let (c1, o1) = Self.run(gh, ["release", "download", "v\(v)", "--repo", Self.repo, "--pattern", "*.zip", "--dir", tmp.path])
        guard c1 == 0 else { throw Failure("Download fehlgeschlagen: \(o1)") }
        guard let zip = try fm.contentsOfDirectory(atPath: tmp.path).first(where: { $0.hasSuffix(".zip") }) else {
            throw Failure("ZIP fehlt im Release")
        }
        let unpacked = tmp.appendingPathComponent("x")
        let (c2, o2) = Self.run("/usr/bin/ditto", ["-x", "-k", tmp.appendingPathComponent(zip).path, unpacked.path])
        guard c2 == 0 else { throw Failure("Entpacken fehlgeschlagen: \(o2)") }
        let newContents = unpacked.appendingPathComponent("T3 Usage.app/Contents")
        guard fm.fileExists(atPath: newContents.appendingPathComponent("MacOS/T3Usage").path) else {
            throw Failure("App im ZIP nicht gefunden")
        }

        // Inhalt des laufenden Bundles austauschen (geht ohne Adminrechte, solange das Bundle dem Benutzer gehört)
        let bundle = URL(fileURLWithPath: Bundle.main.bundlePath)
        guard fm.isWritableFile(atPath: bundle.path) else { throw Failure("Keine Schreibrechte für \(bundle.path)") }
        let cur = bundle.appendingPathComponent("Contents")
        let staged = bundle.appendingPathComponent("Contents.new")
        let old = bundle.appendingPathComponent("Contents.old")
        try? fm.removeItem(at: staged)
        try? fm.removeItem(at: old)
        let (c3, o3) = Self.run("/usr/bin/ditto", [newContents.path, staged.path])
        guard c3 == 0 else { throw Failure("Kopieren fehlgeschlagen: \(o3)") }
        try fm.moveItem(at: cur, to: old)
        do { try fm.moveItem(at: staged, to: cur) } catch { try? fm.moveItem(at: old, to: cur); throw error }
        try? fm.removeItem(at: old)
        Self.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", bundle.path])

        guard relaunch else { return }
        // Neu starten, sobald diese Instanz beendet ist
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1.5; /usr/bin/open \"$0\"", bundle.path]
        try p.run()
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}

// MARK: - App (Statusleiste, Popover, Dock, Fenster, Menü)

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = UsageStore()
    let settings = AppSettings()
    let ui = PopoverState()
    let dashUI = PopoverState()
    let updater = Updater()
    let settingsState = SettingsWindowState()
    let popover = NSPopover()
    var items: [String: NSStatusItem] = [:]
    var shownKey: String?
    var dashboardWindow: NSWindow?
    var settingsWindow: NSWindow?
    var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMenu()
        applyDockPolicy(settings.showInDock)

        let host = NSHostingController(rootView: PopoverRoot(store: store, settings: settings, ui: ui,
                                                             onSettings: { [weak self] in self?.openSettings() }))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true

        for pub in [store.objectWillChange.eraseToAnyPublisher(), settings.objectWillChange.eraseToAnyPublisher()] {
            pub.receive(on: RunLoop.main).sink { [weak self] _ in self?.refreshItems() }.store(in: &cancellables)
        }
        settings.$showInDock.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] on in self?.applyDockPolicy(on) }.store(in: &cancellables)
        refreshItems()

        if ProcessInfo.processInfo.environment["T3USAGE_DEBUG"] == "settings" { openSettings(tab: "about") }

        // Beim allerersten Start die Übersicht zeigen, damit man die App auch findet
        if !UserDefaults.standard.bool(forKey: "launchedBefore") {
            UserDefaults.standard.set(true, forKey: "launchedBefore")
            showDashboard()
        }
    }

    /// Doppelklick auf die App oder Klick aufs Dock-Symbol, während sie läuft
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDashboard()
        return false
    }

    func applyDockPolicy(_ on: Bool) {
        NSApp.setActivationPolicy(on ? .regular : .accessory)
        if !on { DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) } }
    }

    // MARK: Menü

    @discardableResult
    func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        menu.addItem(item)
        return item
    }

    func buildMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let app = NSMenu(title: "T3 Usage")
        add(app, "Über T3 Usage", #selector(showAbout), target: self)
        app.addItem(.separator())
        add(app, "Einstellungen …", #selector(showSettingsAction), ",", target: self)
        add(app, "Nach Updates suchen …", #selector(checkForUpdates), target: self)
        app.addItem(.separator())
        add(app, "Übersicht öffnen", #selector(showDashboardAction), "0", target: self)
        app.addItem(.separator())
        add(app, "T3 Usage ausblenden", #selector(NSApplication.hide(_:)), "h")
        add(app, "T3 Usage beenden", #selector(NSApplication.terminate(_:)), "q")
        appItem.submenu = app

        let winItem = NSMenuItem()
        main.addItem(winItem)
        let win = NSMenu(title: "Fenster")
        add(win, "Schließen", #selector(NSWindow.performClose(_:)), "w")
        add(win, "Im Dock ablegen", #selector(NSWindow.performMiniaturize(_:)), "m")
        winItem.submenu = win
        NSApp.windowsMenu = win
        return main
    }

    @objc func showAbout() { openSettings(tab: "about") }
    @objc func showSettingsAction() { openSettings() }
    @objc func showDashboardAction() { showDashboard() }
    @objc func checkForUpdates() { openSettings(tab: "about"); updater.check() }

    // MARK: Fenster

    func showDashboard() {
        if dashboardWindow == nil {
            let host = NSHostingController(rootView: PopoverRoot(store: store, settings: settings, ui: dashUI,
                                                                 onSettings: { [weak self] in self?.openSettings() }))
            // Fenster: Größe über Auto Layout aus dem SwiftUI-Inhalt (Standard-sizingOptions)
            let w = NSWindow(contentViewController: host)
            w.title = "T3 Usage"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            dashboardWindow = w
            fit(w)
            w.center()
            w.setFrameAutosaveName("T3UsageDashboard")
            // Höhe mitführen, wenn sich der Inhalt ändert (z. B. Anbieter kommen dazu)
            dashUI.$contentHeight.removeDuplicates().receive(on: RunLoop.main)
                .sink { [weak self] _ in DispatchQueue.main.async { if let w = self?.dashboardWindow { self?.fit(w) } } }
                .store(in: &cancellables)
        }
        popover.performClose(nil)
        store.reload()
        NSApp.activate(ignoringOtherApps: true)
        if let w = dashboardWindow { fit(w) }
        dashboardWindow?.makeKeyAndOrderFront(nil)
        if ProcessInfo.processInfo.environment["T3USAGE_DEBUG"] != nil, let w = dashboardWindow {
            FileHandle.standardError.write("dashboard frame=\(w.frame)\n".data(using: .utf8)!)
        }
    }

    /// Fenstergröße auf den SwiftUI-Inhalt setzen, obere Kante bleibt stehen.
    func fit(_ w: NSWindow) {
        guard let v = w.contentView else { return }
        v.layoutSubtreeIfNeeded()
        let size = v.fittingSize
        guard size.width > 10, size.height > 10 else { return }
        let top = w.frame.maxY
        w.setContentSize(size)
        var f = w.frame
        f.origin.y = top - f.height
        w.setFrame(f, display: true)
    }

    func openSettings(tab: String? = nil) {
        if let tab { settingsState.tab = tab }
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsWindowView(store: store, settings: settings,
                                                                        updater: updater, state: settingsState))
            let w = NSWindow(contentViewController: host)
            w.title = "Einstellungen"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 440, height: 580))
            w.center()
            settingsWindow = w
        }
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        if ProcessInfo.processInfo.environment["T3USAGE_DEBUG"] != nil, let w = settingsWindow {
            FileHandle.standardError.write("settings frame=\(w.frame)\n".data(using: .utf8)!)
        }
    }

    // MARK: Statusleiste

    func refreshItems() {
        var keys = settings.menuQuotas.filter { store.lookup($0) != nil }
        if keys.isEmpty { keys = ["_logo"] }
        for (k, item) in items where !keys.contains(k) {
            NSStatusBar.system.removeStatusItem(item)
            items[k] = nil
        }
        let opts = MenuBarRenderer.Options(style: settings.style, monochrome: settings.monochrome,
                                           showLabel: settings.showLabel, paceColors: settings.paceColors)
        for key in keys {
            let item: NSStatusItem
            if let existing = items[key] { item = existing } else {
                item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.autosaveName = "t3usage-" + key.replacingOccurrences(of: "/", with: "-")
                item.button?.target = self
                item.button?.action = #selector(clicked(_:))
                item.button?.identifier = NSUserInterfaceItemIdentifier(key)
                item.button?.imageScaling = .scaleProportionallyDown
                items[key] = item
            }
            if key == "_logo" {
                item.button?.image = MenuBarRenderer.logo()
                item.button?.toolTip = "T3 Usage"
            } else if let (p, w) = store.lookup(key) {
                item.button?.image = MenuBarRenderer.image(QuotaSample(provider: p, window: w), opts)
                item.button?.toolTip = "\(p.name) · \(UsageRow(window: w, siblings: p.windows, now: Date()).title): \(Int(w.usedPercent)) %"
            }
        }
    }

    @objc func clicked(_ sender: NSStatusBarButton) {
        let key = sender.identifier?.rawValue ?? ""
        if popover.isShown {
            popover.performClose(nil)
            if shownKey == key { return }
        }
        shownKey = key
        ui.primaryId = key == "_logo" ? nil : key.split(separator: "/").first.map(String.init)
        store.reload()
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
enum T3UsageMain {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            Snapshot.run(dir: args[i + 1]); return
        }
        // Update ohne Oberfläche: T3Usage --update
        if args.contains("--update") {
            let u = Updater()
            guard let gh = Updater.ghPath() else { print("gh nicht gefunden"); exit(1) }
            let (code, out) = Updater.run(gh, ["api", "repos/\(Updater.repo)/releases/latest", "--jq", ".tag_name"])
            guard code == 0, out.hasPrefix("v") else { print("Fehler: \(out)"); exit(1) }
            let latest = String(out.dropFirst())
            guard Updater.isNewer(latest, than: u.current) else { print("Aktuell (\(u.current))"); exit(0) }
            do { try u.performInstall(latest, relaunch: false); print("Aktualisiert: \(u.current) → \(latest)") }
            catch { print("Fehler: \(error.localizedDescription)"); exit(1) }
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

// MARK: - Entwickler-Hilfe: Vorschaubilder ohne Menüleiste

enum Snapshot {
    static func save<V: View>(_ view: V, _ path: String) {
        NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
            let r = ImageRenderer(content: view.environment(\.colorScheme, .dark))
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: path))
            }
        }
    }

    static func run(dir: String) {
        _ = NSApplication.shared
        let store = UsageStore(), settings = AppSettings()
        settings.showStale = false
        save(PopoverRoot(store: store, settings: settings, ui: PopoverState(), snapshot: true), dir + "/popover.png")

        let bg = Color(white: 0.14)
        save(GeneralSettingsView(settings: settings).padding(16).frame(width: 440).background(bg), dir + "/settings-general.png")
        save(MenuBarSettingsView(store: store, settings: settings).padding(16).frame(width: 440).background(bg), dir + "/settings-menubar.png")
        save(AboutView(updater: Updater()).padding(16).frame(width: 440).background(bg), dir + "/settings-about.png")

        let samples = store.providers.filter { !$0.isStale }.flatMap { p in p.windows.map { QuotaSample(provider: p, window: $0) } }
        let bar = VStack(alignment: .leading, spacing: 10) {
            ForEach(IconStyle.allCases) { st in
                HStack(spacing: 12) {
                    Text(st.title).font(.system(size: 10)).foregroundColor(.gray).frame(width: 50, alignment: .leading)
                    ForEach(Array(samples.enumerated()), id: \.offset) { _, s in
                        Image(nsImage: MenuBarRenderer.image(s, .init(style: st, monochrome: false, showLabel: true, paceColors: true)))
                    }
                }
            }
        }
        .padding(12)
        .background(Color(white: 0.16))
        save(bar, dir + "/menubar.png")
    }
}
