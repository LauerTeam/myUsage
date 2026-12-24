import Foundation

enum UsageCache {
    static let snapshotKey = "cachedSnapshot"
    static let fileName = "usage-cache.json"

    static func load() -> CachedSnapshot? {
        if let url = fileURL(), let data = try? Data(contentsOf: url),
           let snapshot = try? JSONDecoder().decode(CachedSnapshot.self, from: data) {
            return snapshot
        }
        if let data = AppGroup.defaults.data(forKey: snapshotKey),
           let snapshot = try? JSONDecoder().decode(CachedSnapshot.self, from: data) {
            return snapshot
        }
        return nil
    }

    static func load(matching sourceURL: String) -> CachedSnapshot? {
        guard let snapshot = load() else { return nil }
        guard snapshot.sourceURL == sourceURL else { return nil }
        return snapshot
    }

    static func save(_ snapshot: CachedSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        AppGroup.defaults.set(data, forKey: snapshotKey)
        if let url = fileURL() {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: [.atomic])
        }
    }

    static func clear() {
        AppGroup.defaults.removeObject(forKey: snapshotKey)
        if let url = fileURL() {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func clearIfMismatched(sourceURL: String?) {
        guard let snapshot = load() else { return }
        if sourceURL == nil || snapshot.sourceURL != sourceURL {
            clear()
        }
    }

    private static func fileURL() -> URL? {
        AppGroup.containerURL?.appendingPathComponent(fileName)
    }
}
