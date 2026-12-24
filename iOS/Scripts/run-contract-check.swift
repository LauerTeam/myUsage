import Foundation

@main
enum ContractCheck {
    static var failures = 0

    static func expect(_ condition: Bool, _ message: String) {
        if condition {
            print("ok  \(message)")
        } else {
            failures += 1
            print("FAIL \(message)")
        }
    }

    static func expectThrows(_ message: String, _ body: () throws -> Void) {
        do {
            try body()
            failures += 1
            print("FAIL \(message) (kein Fehler)")
        } catch {
            print("ok  \(message)")
        }
    }

    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
        let payload = try UsageJSON.decode(Data(contentsOf: root.appendingPathComponent("Fixtures/usage.json")))
        expect(payload.version == 1, "Version 1")
        expect(payload.quotas.count == 2, "zwei Kontingente")
        expect(payload.quotas[0].id == "claude/5h", "stabile ID")
        expect(payload.quotas[0].usedPercent == 12.5, "usedPercent")
        expect(payload.quotas[1].resetsAt == nil, "resetsAt null")

        let mixed = try UsageJSON.decode(Data(contentsOf: root.appendingPathComponent("Fixtures/usage-null-window.json")))
        expect(mixed.quotas.count == 3, "gemischter Export bleibt lesbar")
        expect(mixed.quotas[1].windowMinutes == nil, "windowMinutes null")
        expect(mixed.quotas[2].windowMinutes == nil, "windowMinutes fehlt")
        expect(mixed.quotas[1].elapsedFraction(now: Date(timeIntervalSince1970: 1_766_577_600)) == nil, "kein Tempo ohne Fensterdauer")
        expect(mixed.quotas[0].windowMinutes == 300, "gültige Fensterdauer bleibt erhalten")

        let empty = try UsageJSON.decode(Data(contentsOf: root.appendingPathComponent("Fixtures/usage-empty.json")))
        expect(empty.quotas.isEmpty, "leerer Export ist gültig")

        expectThrows("unbekannte Version") {
            _ = try UsageJSON.decode(Data(#"{"version":2,"generatedAt":1,"quotas":[{"id":"a","provider":"Claude","label":"5H","usedPercent":1,"windowMinutes":300,"resetsAt":null,"checkedAt":1}]}"#.utf8))
        }
        expectThrows("doppelte ID") {
            _ = try UsageJSON.decode(Data(#"{"version":1,"generatedAt":1,"quotas":[{"id":"a","provider":"Claude","label":"5H","usedPercent":1,"windowMinutes":300,"resetsAt":null,"checkedAt":1},{"id":"a","provider":"Codex","label":"7D","usedPercent":2,"windowMinutes":60,"resetsAt":null,"checkedAt":1}]}"#.utf8))
        }
        expectThrows("ungültige vorhandene Fensterdauer") {
            _ = try UsageJSON.decode(Data(#"{"version":1,"generatedAt":1,"quotas":[{"id":"a","provider":"Claude","label":"5H","usedPercent":1,"windowMinutes":0,"resetsAt":null,"checkedAt":1}]}"#.utf8))
        }

        let usage = try TailscaleURL.usageURL(fromBase: "https://MacMini.Tailnet.ts.net/")
        expect(usage.absoluteString == "https://macmini.tailnet.ts.net/usage.json", "HTTPS-Basis wird zu /usage.json")
        expectThrows("HTTP abgelehnt") { _ = try TailscaleURL.normalizeBase("http://macmini.tailnet.ts.net") }
        expectThrows("fremde Domain abgelehnt") { _ = try TailscaleURL.normalizeBase("https://example.com") }
        expectThrows("Suffix-Trick abgelehnt") { _ = try TailscaleURL.normalizeBase("https://macmini.tailnet.ts.net.evil.example") }
        expectThrows("IP abgelehnt") { _ = try TailscaleURL.normalizeBase("https://100.64.0.1") }
        expectThrows("Pfad abgelehnt") { _ = try TailscaleURL.normalizeBase("https://macmini.tailnet.ts.net/usage.json") }
        expectThrows("Zugangsdaten abgelehnt") { _ = try TailscaleURL.normalizeBase("https://user:pass@macmini.tailnet.ts.net") }

        let requested = URL(string: "https://macmini.tailnet.ts.net/usage.json")!
        let redirect = HTTPURLResponse(url: requested, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": "https://example.com"])!
        expectThrows("Weiterleitung abgelehnt") {
            try TailscaleURL.assertNoRedirect(response: redirect, requested: requested)
        }

        let now = Date(timeIntervalSince1970: 1_000_000)
        let quota = UsageQuota(id: "claude/5h", provider: "Claude", label: "5H", usedPercent: 50, windowMinutes: 300, resetsAt: now.addingTimeInterval(150 * 60), checkedAt: now.addingTimeInterval(-120))
        expect(abs((quota.elapsedFraction(now: now) ?? -1) - 0.5) < 0.0001, "Tempo-Anteil")
        expect(!quota.isResetDue(now: now), "Reset noch nicht fällig")
        expect(quota.freshness(now: now) == .fresh, "frisch")

        let due = UsageQuota(id: "claude/5h", provider: "Claude", label: "5H", usedPercent: 50, windowMinutes: 300, resetsAt: now.addingTimeInterval(-10), checkedAt: now.addingTimeInterval(-7 * 3600))
        expect(due.isResetDue(now: now), "Reset fällig")
        expect(due.elapsedFraction(now: now) == nil, "kein Tempo nach fälligem Reset")
        expect(due.freshness(now: now) == .stale, "veraltet")
        expect(TimeFormat.resetLine(for: due, now: now)?.contains("Reset fällig") == true, "Label Reset fällig")
        expect(TimeFormat.resetLine(for: due, now: now)?.contains("Zurückgesetzt") != true, "kein Label Zurückgesetzt")

        UsageCache.clear()
        let cached = CachedSnapshot(
            fetchedAt: now,
            sourceURL: "https://macmini.tailnet.ts.net/usage.json",
            payload: empty
        )
        UsageCache.save(cached)
        expect(UsageCache.load(matching: "https://macmini.tailnet.ts.net/usage.json") != nil, "Cache zur eigenen Quelle")
        expect(UsageCache.load(matching: "https://other.tailnet.ts.net/usage.json") == nil, "Cache nicht für fremde Quelle")
        UsageCache.clearIfMismatched(sourceURL: nil)
        expect(UsageCache.load() == nil, "Cache nach Entfernen der Adresse leer")

        expect(SharedSelection.reconciledProvider("Claude", providers: ["Claude", "Codex"]) == "Claude", "Filter bleibt bei vorhandenem Anbieter")
        expect(SharedSelection.reconciledProvider("Claude", providers: ["Codex"]) == nil, "Filter fällt auf Alle, wenn der Anbieter fehlt")
        expect(SharedSelection.reconciledProvider("Claude", providers: []) == nil, "Filter fällt auf Alle ohne Anbieter")
        expect(SharedSelection.reconciledProvider(nil, providers: ["Codex"]) == nil, "Alle bleibt Alle")

        if failures > 0 {
            fputs("\(failures) Prüfung(en) fehlgeschlagen\n", stderr)
            exit(1)
        }
        print("alle Prüfungen bestanden")
    }
}
