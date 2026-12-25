import SwiftUI

struct HeaderView: View {
    @Environment(\.cardPalette) private var ink
    let date: Date
    var compact = false

    var body: some View {
        let layout = compact
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 7))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        layout {
            Text(Formatting.weekdayTitle(for: date))
                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                .foregroundStyle(ink.weekday)
            Text(Formatting.dateTitle(for: date))
                .foregroundStyle(ink.title)
                .font(.system(size: compact ? 16 : 22, weight: .bold, design: .rounded))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine)
    }
}
