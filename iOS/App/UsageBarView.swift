import SwiftUI

struct UsageBarView: View {
    let percent: Double
    let elapsed: Double?
    let fill: Color
    let tick: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                    .fill(fill)
                    .frame(width: max(0, width * min(max(percent, 0), 100) / 100))
            }
            .overlay(alignment: .leading) {
                if let elapsed {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(tick)
                        .frame(width: 2.5, height: height + 4)
                        .offset(x: round(width * elapsed) - 0.75)
                }
            }
        }
        .frame(height: height)
    }
}
