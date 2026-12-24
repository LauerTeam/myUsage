import Foundation

enum UsageClientError: LocalizedError, Equatable {
    case missingBaseURL
    case invalidResponse
    case httpStatus(Int)
    case timeout
    case transport(String)
    case validation(String)
    case superseded

    var errorDescription: String? {
        switch self {
        case .missingBaseURL: return "Keine Tailscale-Adresse hinterlegt."
        case .invalidResponse: return "Ungültige Serverantwort."
        case .httpStatus(let code): return "Server antwortet mit Status \(code)."
        case .timeout: return "Zeitüberschreitung beim Abruf."
        case .transport(let message): return message
        case .validation(let message): return message
        case .superseded: return "Die Datenquelle hat sich während des Abrufs geändert."
        }
    }
}

enum UsageFetchResult: Equatable, Sendable {
    case live(CachedSnapshot)
    case cached(CachedSnapshot, error: String)
    case empty(error: String)
}

final class RedirectDenyingDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

enum UsageClient {
    static let requestTimeout: TimeInterval = 12

    static func configuredUsageURL(from baseURLString: String) -> URL? {
        let trimmed = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return try? TailscaleURL.usageURL(fromBase: trimmed)
    }

    static func fetch(baseURLString: String, session: URLSession? = nil) async throws -> CachedSnapshot {
        let usageURL: URL
        do {
            usageURL = try TailscaleURL.usageURL(fromBase: baseURLString)
        } catch {
            throw UsageClientError.validation(error.localizedDescription)
        }

        var request = URLRequest(url: usageURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: requestTimeout)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("myUsage-iOS/1.0", forHTTPHeaderField: "User-Agent")

        let ownedSession: URLSession
        let delegate: RedirectDenyingDelegate?
        if let session {
            ownedSession = session
            delegate = nil
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = requestTimeout
            config.timeoutIntervalForResource = requestTimeout
            config.httpShouldSetCookies = false
            config.httpCookieAcceptPolicy = .never
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.tlsMinimumSupportedProtocolVersion = .TLSv12
            delegate = RedirectDenyingDelegate()
            ownedSession = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        }
        defer {
            if session == nil { ownedSession.finishTasksAndInvalidate() }
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await ownedSession.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw UsageClientError.timeout
        } catch {
            throw UsageClientError.transport(error.localizedDescription)
        }

        do {
            try TailscaleURL.assertNoRedirect(response: response, requested: usageURL)
        } catch {
            throw UsageClientError.validation(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { throw UsageClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if (300..<400).contains(http.statusCode) {
                throw UsageClientError.validation(TailscaleURLError.redirectRejected.localizedDescription)
            }
            throw UsageClientError.httpStatus(http.statusCode)
        }

        let payload: UsagePayload
        do {
            payload = try UsageJSON.decode(data)
        } catch {
            throw UsageClientError.validation(error.localizedDescription)
        }

        return CachedSnapshot(
            fetchedAt: Date(),
            sourceURL: usageURL.absoluteString,
            payload: payload
        )
    }

    static func refresh(baseURLString: String? = nil) async -> UsageFetchResult {
        let requested = (baseURLString ?? SharedSelection.baseURLString).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requested.isEmpty else {
            clearSource()
            return .empty(error: UsageClientError.missingBaseURL.localizedDescription)
        }

        let usageURL: URL
        do {
            usageURL = try TailscaleURL.usageURL(fromBase: requested)
        } catch {
            clearSource()
            return .empty(error: error.localizedDescription)
        }

        let source = usageURL.absoluteString
        UsageCache.clearIfMismatched(sourceURL: source)
        let token = RefreshCoordinator.begin(source: source)

        do {
            let snapshot = try await fetch(baseURLString: requested)
            guard isStillCurrent(token: token, source: source) else {
                return scopedResult(for: currentConfiguredSource(), fallbackError: UsageClientError.superseded.localizedDescription)
            }
            UsageCache.save(snapshot)
            return .live(snapshot)
        } catch {
            guard isStillCurrent(token: token, source: source) else {
                return scopedResult(for: currentConfiguredSource(), fallbackError: UsageClientError.superseded.localizedDescription)
            }
            return scopedResult(for: source, fallbackError: error.localizedDescription)
        }
    }

    static func clearSource() {
        UsageCache.clear()
        RefreshCoordinator.invalidate()
    }

    private static func currentConfiguredSource() -> String? {
        configuredUsageURL(from: SharedSelection.baseURLString)?.absoluteString
    }

    private static func isStillCurrent(token: UInt64, source: String) -> Bool {
        RefreshCoordinator.isCurrent(token, source: source) && currentConfiguredSource() == source
    }

    private static func scopedResult(for source: String?, fallbackError: String) -> UsageFetchResult {
        guard let source else {
            UsageCache.clear()
            return .empty(error: fallbackError)
        }
        if let cached = UsageCache.load(matching: source) {
            return .cached(cached, error: fallbackError)
        }
        return .empty(error: fallbackError)
    }
}
