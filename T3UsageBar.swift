// T3 Usage – Menüleisten-App für die Nutzungslimits aus T3 Code.
// Liest ~/.t3/caches/*.json (Feld "usageLimits"), die T3 Code laufend aktualisiert.
import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Datenmodell

struct UsageWindow: Identifiable {
    let id: String
    let kind: String
    let label: String
    let usedPercent: Double
    let resetsAt: Date?
    let durationMins: Double?

    /// Anteil des Zeitfensters, der schon vergangen ist (0…1).
    func elapsedFraction(now: Date) -> Double? {
        guard let r = resetsAt, let d = durationMins, d > 0 else { return nil }
        let remaining = r.timeIntervalSince(now)
        return min(max(1 - remaining / (d * 60), 0), 1)
    }

    /// Wann das Limit beim aktuellen Tempo erreicht wäre (nur wenn vor dem Reset).
    func projectedExhaustion(now: Date) -> Date? {
        guard let r = resetsAt, let d = durationMins, usedPercent > 1,
              let e = elapsedFraction(now: now), e > 0.02 else { return nil }
        let start = r.addingTimeInterval(-d * 60)
        let elapsedSecs = now.timeIntervalSince(start)
        let total = elapsedSecs * 100 / usedPercent
        let hit = start.addingTimeInterval(total)
        return hit < r ? hit : nil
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
        // Aktuelle zuerst, dann nach Name
        providers = result.sorted { a, b in
            if a.isStale != b.isStale { return !a.isStale }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }
}

// MARK: - Hilfen

func usageColor(_ p: Double) -> Color {
    switch p {
    case ..<50: return .green
    case ..<80: return .orange
    default: return .red
    }
}

func shortDuration(_ secs: TimeInterval) -> String {
    let s = max(0, Int(secs))
    let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
    if d > 0 { return "\(d) T \(h) Std" }
    if h > 0 { return "\(h) Std \(m) Min" }
    return "\(m) Min"
}

let dayTime: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "de_DE")
    f.dateFormat = "EE HH:mm"
    return f
}()

func kindLabel(_ w: UsageWindow) -> String {
    switch w.label {
    case "Session": return "5-Std-Fenster"
    case "Weekly": return "Woche"
    default: return w.label
    }
}

// MARK: - Ansichten

struct UsageBar: View {
    let used: Double
    let pace: Double?   // erwarteter Stand 0…100

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(usageColor(used).gradient)
                    .frame(width: max(4, geo.size.width * min(used, 100) / 100))
                if let pace {
                    Rectangle()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: 2, height: geo.size.height + 4)
                        .offset(x: geo.size.width * min(pace, 100) / 100 - 1)
                }
            }
        }
        .frame(height: 7)
    }
}

struct WindowRow: View {
    let w: UsageWindow
    let now: Date

    var body: some View {
        let elapsed = w.elapsedFraction(now: now)
        let expected = elapsed.map { $0 * 100 }
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(kindLabel(w)).font(.system(size: 12, weight: .medium))
                Spacer()
                Text("\(Int(w.usedPercent.rounded())) %")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(usageColor(w.usedPercent))
            }
            UsageBar(used: w.usedPercent, pace: expected)
            HStack(spacing: 6) {
                if let r = w.resetsAt {
                    if r > now {
                        Text("Reset in \(shortDuration(r.timeIntervalSince(now)))")
                    } else {
                        Text("Zurückgesetzt")
                    }
                }
                Spacer()
                paceLabel(expected: expected)
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    func paceLabel(expected: Double?) -> some View {
        if let expected, let r = w.resetsAt, r > now {
            let delta = w.usedPercent - expected
            if let hit = w.projectedExhaustion(now: now) {
                Label("Leer ca. \(dayTime.string(from: hit))", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            } else if delta > 5 {
                Label("Über Plan (+\(Int(delta.rounded())))", systemImage: "hare.fill")
                    .foregroundStyle(.orange)
            } else if delta < -5 {
                Label("Unter Plan (\(Int(delta.rounded())))", systemImage: "tortoise.fill")
                    .foregroundStyle(.green)
            } else {
                Label("Im Plan", systemImage: "checkmark.circle.fill")
            }
        }
    }
}

struct ProviderCard: View {
    let p: Provider
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.name).font(.system(size: 13, weight: .semibold))
                    if let plan = p.plan {
                        Text(plan).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let c = p.checkedAt {
                    Text(p.isStale ? "Stand \(dayTime.string(from: c))" : "vor \(shortDuration(now.timeIntervalSince(c)))")
                        .font(.system(size: 10))
                        .foregroundStyle(p.isStale ? .orange : .secondary)
                }
            }
            ForEach(p.windows) { WindowRow(w: $0, now: now) }
            if let n = p.resetCredits, n > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.counterclockwise.circle.fill")
                    Text("\(n) Reset-Guthaben verfügbar")
                    if let e = p.creditsExpire { Text("· verfällt \(dayTime.string(from: e))") }
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.blue)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
        .opacity(p.isStale ? 0.55 : 1)
    }
}

struct PopoverView: View {
    @ObservedObject var store: UsageStore
    var snapshot = false
    @AppStorage("showStale") var showStale = false
    @AppStorage("pinned") var pinned = ""

    var visible: [Provider] { store.providers.filter { showStale || !$0.isStale } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Nutzung").font(.system(size: 15, weight: .bold))
                Spacer()
                Button { store.reload() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Neu laden")
            }
            if visible.isEmpty {
                Text("Keine aktuellen Daten. Läuft T3 Code?")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 20)
            }
            if snapshot {
                VStack(spacing: 8) { ForEach(visible) { ProviderCard(p: $0, now: store.now) } }
            } else {
                ScrollView {
                    VStack(spacing: 8) { ForEach(visible) { ProviderCard(p: $0, now: store.now) } }
                }
                .frame(maxHeight: 620)
            }
            Divider()
            HStack {
                Picker("Menüleiste", selection: $pinned) {
                    Text("Höchster Wert").tag("")
                    ForEach(store.providers.filter { !$0.isStale }) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: 190)
                Spacer()
                Menu {
                    Toggle("Veraltete Anbieter zeigen", isOn: $showStale)
                    Toggle("Bei Anmeldung starten", isOn: Binding(
                        get: { SMAppService.mainApp.status == .enabled },
                        set: { on in
                            try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                            store.objectWillChange.send()
                        }))
                    Divider()
                    Button("T3 Code öffnen") { openT3() }
                    Divider()
                    Button("Beenden") { NSApp.terminate(nil) }
                } label: { Image(systemName: "gearshape") }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
            }
            .font(.system(size: 11))
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { store.reload() }
    }

    func openT3() {
        let ws = NSWorkspace.shared
        for id in ["T3 Code (Beta)", "T3 Code"] {
            let url = URL(fileURLWithPath: "/Applications/\(id).app")
            if FileManager.default.fileExists(atPath: url.path) {
                ws.openApplication(at: url, configuration: .init()); return
            }
        }
    }
}

struct MenuBarLabel: View {
    @ObservedObject var store: UsageStore
    @AppStorage("pinned") var pinned = ""

    var body: some View {
        let fresh = store.providers.filter { !$0.isStale }
        let pool = pinned.isEmpty ? fresh : fresh.filter { $0.id == pinned }
        // Kürzestes Fenster (z. B. 5 Std) des gewählten Anbieters bzw. höchster Wert insgesamt
        let value: Double? = pinned.isEmpty
            ? pool.flatMap { $0.windows }.map(\.usedPercent).max()
            : pool.first?.windows.map(\.usedPercent).max()
        HStack(spacing: 3) {
            Image(systemName: "gauge.with.dots.needle.33percent")
            if let value { Text("\(Int(value.rounded()))%").monospacedDigit() }
        }
    }
}

@main
struct T3UsageBarApp: App {
    @StateObject private var store = UsageStore()
    init() {
        // Entwickler-Hilfe: T3Usage --snapshot datei.png rendert das Popover als Bild
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            DispatchQueue.main.async {
                let r = ImageRenderer(content: PopoverView(store: UsageStore(), snapshot: true).background(Color(nsColor: .windowBackgroundColor)))
                r.scale = 2
                if let img = r.nsImage, let tiff = img.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: args[i + 1]))
                }
                exit(0)
            }
        }
    }
    var body: some Scene {
        MenuBarExtra {
            PopoverView(store: store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}
