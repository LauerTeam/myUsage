import XCTest

final class UsageContractTests: XCTestCase {
    func testFixtureDecodes() throws {
        let data = try fixtureData("usage")
        let payload = try UsageJSON.decode(data)
        XCTAssertEqual(payload.version, 1)
        XCTAssertEqual(payload.quotas.count, 2)
        XCTAssertEqual(payload.quotas[0].id, "claude/5h")
        XCTAssertEqual(payload.quotas[0].usedPercent, 12.5)
        XCTAssertNil(payload.quotas[1].resetsAt)
    }

    func testNullAndMissingWindowMinutesDecodeWithoutPace() throws {
        let payload = try UsageJSON.decode(try fixtureData("usage-null-window"))
        XCTAssertEqual(payload.quotas.count, 3)
        XCTAssertEqual(payload.quotas[0].windowMinutes, 300)
        XCTAssertNil(payload.quotas[1].windowMinutes)
        XCTAssertNil(payload.quotas[2].windowMinutes)
        XCTAssertNil(payload.quotas[1].elapsedFraction(now: Date(timeIntervalSince1970: 1_766_577_600)))
        XCTAssertNil(payload.quotas[2].duration)
    }

    func testEmptyQuotasAreValid() throws {
        let payload = try UsageJSON.decode(try fixtureData("usage-empty"))
        XCTAssertEqual(payload.version, 1)
        XCTAssertTrue(payload.quotas.isEmpty)
    }

    func testRejectsUnknownVersion() {
        let json = """
        {"version":2,"generatedAt":1766577600,"quotas":[{"id":"a","provider":"Claude","label":"5H","usedPercent":1,"windowMinutes":300,"resetsAt":null,"checkedAt":1766577600}]}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try UsageJSON.decode(json))
    }

    func testRejectsDuplicateIDs() {
        let json = """
        {"version":1,"generatedAt":1766577600,"quotas":[
          {"id":"a","provider":"Claude","label":"5H","usedPercent":1,"windowMinutes":300,"resetsAt":null,"checkedAt":1766577600},
          {"id":"a","provider":"Codex","label":"7D","usedPercent":2,"windowMinutes":10080,"resetsAt":null,"checkedAt":1766577600}
        ]}
        """.data(using: .utf8)!
        XCTAssertThrowsError(try UsageJSON.decode(json))
    }

    func testTailscaleURLAcceptsHTTPSBase() throws {
        let url = try TailscaleURL.usageURL(fromBase: "https://macmini.tailnet.ts.net/")
        XCTAssertEqual(url.absoluteString, "https://macmini.tailnet.ts.net/usage.json")
    }

    func testTailscaleURLRejectsHTTP() {
        XCTAssertThrowsError(try TailscaleURL.normalizeBase("http://macmini.tailnet.ts.net"))
    }

    func testTailscaleURLRejectsForeignHost() {
        XCTAssertThrowsError(try TailscaleURL.normalizeBase("https://example.com"))
        XCTAssertThrowsError(try TailscaleURL.normalizeBase("https://macmini.tailnet.ts.net.evil.example"))
        XCTAssertThrowsError(try TailscaleURL.normalizeBase("https://127.0.0.1"))
    }

    func testTailscaleURLRejectsPathAndCredentials() {
        XCTAssertThrowsError(try TailscaleURL.normalizeBase("https://macmini.tailnet.ts.net/usage.json"))
        XCTAssertThrowsError(try TailscaleURL.normalizeBase("https://user:pass@macmini.tailnet.ts.net"))
        XCTAssertThrowsError(try TailscaleURL.normalizeBase("https://macmini.tailnet.ts.net?x=1"))
    }

    func testRedirectIsRejected() {
        let requested = URL(string: "https://macmini.tailnet.ts.net/usage.json")!
        let response = HTTPURLResponse(url: requested, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": "https://example.com"])!
        XCTAssertThrowsError(try TailscaleURL.assertNoRedirect(response: response, requested: requested))
    }

    func testPaceAndResetDue() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let quota = UsageQuota(
            id: "claude/5h",
            provider: "Claude",
            label: "5H",
            usedPercent: 50,
            windowMinutes: 300,
            resetsAt: now.addingTimeInterval(150 * 60),
            checkedAt: now.addingTimeInterval(-120)
        )
        XCTAssertEqual(quota.elapsedFraction(now: now) ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertFalse(quota.isResetDue(now: now))
        XCTAssertEqual(quota.freshness(now: now), .fresh)

        let due = UsageQuota(
            id: "claude/5h",
            provider: "Claude",
            label: "5H",
            usedPercent: 50,
            windowMinutes: 300,
            resetsAt: now.addingTimeInterval(-10),
            checkedAt: now.addingTimeInterval(-7 * 3600)
        )
        XCTAssertTrue(due.isResetDue(now: now))
        XCTAssertNil(due.elapsedFraction(now: now))
        XCTAssertEqual(due.freshness(now: now), .stale)
        XCTAssertEqual(TimeFormat.resetLine(for: due, now: now)?.contains("Reset fällig"), true)
        XCTAssertEqual(TimeFormat.resetLine(for: due, now: now)?.contains("Zurückgesetzt"), false)
    }

    func testCacheIsScopedToSourceURL() {
        UsageCache.clear()
        let snapshot = CachedSnapshot(
            fetchedAt: Date(),
            sourceURL: "https://macmini.tailnet.ts.net/usage.json",
            payload: UsagePayload(version: 1, generatedAt: Date(), quotas: [])
        )
        UsageCache.save(snapshot)
        XCTAssertNotNil(UsageCache.load(matching: "https://macmini.tailnet.ts.net/usage.json"))
        XCTAssertNil(UsageCache.load(matching: "https://other.tailnet.ts.net/usage.json"))
        UsageCache.clearIfMismatched(sourceURL: "https://other.tailnet.ts.net/usage.json")
        XCTAssertNil(UsageCache.load())
    }

    func testProviderFilterResetsWhenProviderDisappears() {
        XCTAssertEqual(SharedSelection.reconciledProvider("Claude", providers: ["Claude", "Codex"]), "Claude")
        XCTAssertNil(SharedSelection.reconciledProvider("Claude", providers: ["Codex"]))
        XCTAssertNil(SharedSelection.reconciledProvider("Claude", providers: []))
        XCTAssertNil(SharedSelection.reconciledProvider(nil, providers: ["Codex"]))
    }

    private func fixtureData(_ name: String) throws -> Data {
        let bundle = Bundle(for: UsageContractTests.self)
        if let url = bundle.url(forResource: name, withExtension: "json") {
            return try Data(contentsOf: url)
        }
        let fallback = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try Data(contentsOf: fallback)
    }
}
