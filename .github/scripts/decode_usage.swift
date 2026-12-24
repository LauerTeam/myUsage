import Foundation

@main
enum DecodeUsage {
    static func main() {
        guard CommandLine.arguments.count == 2 else {
            fputs("usage: decode_usage <usage.json>\n", stderr)
            exit(2)
        }

        do {
            let url = URL(fileURLWithPath: CommandLine.arguments[1])
            let payload = try UsageJSON.decode(Data(contentsOf: url))
            let ids = payload.quotas.map(\.id)
            let windows: [Any] = payload.quotas.map { quota in
                if let minutes = quota.windowMinutes {
                    return minutes
                }
                return NSNull()
            }
            let summary: [String: Any] = [
                "ok": true,
                "version": payload.version,
                "quotaCount": payload.quotas.count,
                "ids": ids,
                "windowMinutes": windows,
            ]
            let data = try JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys])
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        } catch {
            fputs("decode failed: \(error)\n", stderr)
            exit(1)
        }
    }
}
