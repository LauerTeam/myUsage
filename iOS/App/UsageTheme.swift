import SwiftUI
import UIKit

enum UsageTheme {
    static let green = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 60/255, green: 199/255, blue: 95/255, alpha: 1)
            : UIColor(red: 27/255, green: 107/255, blue: 52/255, alpha: 1)
    })

    static func statusColor(_ level: UsageStatusLevel) -> Color {
        switch level {
        case .safe: return green
        case .moderate: return .orange
        case .critical: return .red
        }
    }

    static func paceColor(_ pace: PaceStatus?) -> Color {
        guard let pace else { return Color.primary }
        switch pace {
        case .comfortable: return .green
        case .onTrack: return .teal
        case .warming: return .yellow
        case .pressing: return .orange
        case .critical: return .red
        case .runaway: return .purple
        }
    }

    static func symbol(for provider: String) -> String {
        let name = provider.lowercased()
        if name.contains("claude") || name.contains("anthropic") { return "asterisk" }
        if name.contains("codex") || name.contains("openai") { return "hexagon" }
        if name.contains("antigravity") { return "sparkles" }
        if name.contains("grok") { return "bolt.horizontal" }
        if name.contains("cursor") { return "circle.grid.2x2" }
        return "gauge.with.dots.needle.67percent"
    }
}
