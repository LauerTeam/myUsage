import Foundation

enum TailscaleURLError: LocalizedError, Equatable {
    case empty
    case notHTTPS
    case invalidHost
    case notTailscale
    case hasCredentials
    case hasQueryOrFragment
    case unexpectedPath
    case unexpectedPort
    case redirectRejected

    var errorDescription: String? {
        switch self {
        case .empty: return "Bitte eine Tailscale-Adresse eintragen."
        case .notHTTPS: return "Nur HTTPS-Adressen sind erlaubt."
        case .invalidHost: return "Der Hostname ist ungültig."
        case .notTailscale: return "Die Adresse muss auf .ts.net enden."
        case .hasCredentials: return "Benutzername oder Passwort in der URL sind nicht erlaubt."
        case .hasQueryOrFragment: return "Query und Fragment in der URL sind nicht erlaubt."
        case .unexpectedPath: return "Bitte nur die Basis-Adresse ohne Pfad eintragen."
        case .unexpectedPort: return "Nur der HTTPS-Standardport 443 ist erlaubt."
        case .redirectRejected: return "Weiterleitungen sind nicht erlaubt."
        }
    }
}

enum TailscaleURL {
    static func normalizeBase(_ raw: String) throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TailscaleURLError.empty }

        guard var components = URLComponents(string: trimmed) else {
            throw TailscaleURLError.invalidHost
        }
        guard let scheme = components.scheme?.lowercased(), scheme == "https" else {
            throw TailscaleURLError.notHTTPS
        }
        if components.user != nil || components.password != nil {
            throw TailscaleURLError.hasCredentials
        }
        if components.query != nil || components.fragment != nil {
            throw TailscaleURLError.hasQueryOrFragment
        }
        if let port = components.port, port != 443 {
            throw TailscaleURLError.unexpectedPort
        }

        let path = components.path
        if !(path.isEmpty || path == "/") {
            throw TailscaleURLError.unexpectedPath
        }

        guard let host = components.host?.trimmingCharacters(in: .whitespacesAndNewlines), !host.isEmpty else {
            throw TailscaleURLError.invalidHost
        }
        try validateHost(host)

        components.scheme = "https"
        components.host = host.lowercased()
        components.port = nil
        components.path = ""
        components.query = nil
        components.fragment = nil
        components.user = nil
        components.password = nil

        guard let url = components.url else { throw TailscaleURLError.invalidHost }
        return url
    }

    static func usageURL(fromBase raw: String) throws -> URL {
        try usageURL(fromBase: normalizeBase(raw))
    }

    static func usageURL(fromBase base: URL) throws -> URL {
        let normalized = try normalizeBase(base.absoluteString)
        return normalized.appendingPathComponent("usage.json")
    }

    static func validateHost(_ host: String) throws {
        let lowered = host.lowercased()
        if lowered.contains(":") { throw TailscaleURLError.invalidHost }
        if isIPv4(lowered) { throw TailscaleURLError.notTailscale }
        let labels = lowered.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 3 else { throw TailscaleURLError.notTailscale }
        guard labels.suffix(2) == ["ts", "net"] else { throw TailscaleURLError.notTailscale }
        for label in labels {
            guard isValidLabel(String(label)) else { throw TailscaleURLError.invalidHost }
        }
    }

    static func assertNoRedirect(response: URLResponse, requested: URL) throws {
        guard let http = response as? HTTPURLResponse else { return }
        if (300..<400).contains(http.statusCode) {
            throw TailscaleURLError.redirectRejected
        }
        guard let finalURL = http.url else { return }
        let requestedHost = requested.host?.lowercased()
        let finalHost = finalURL.host?.lowercased()
        if requestedHost != finalHost || finalURL.scheme?.lowercased() != "https" {
            throw TailscaleURLError.redirectRejected
        }
        if finalURL.path != requested.path {
            throw TailscaleURLError.redirectRejected
        }
    }

    private static func isValidLabel(_ label: String) -> Bool {
        guard !label.isEmpty, label.count <= 63 else { return false }
        guard label.first != "-", label.last != "-" else { return false }
        return label.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) || scalar == "-"
        }
    }

    private static func isIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let value = Int(part), (0...255).contains(value) else { return false }
            return String(value) == part || part == "0"
        }
    }
}
