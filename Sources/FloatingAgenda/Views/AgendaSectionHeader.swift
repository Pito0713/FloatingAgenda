import SwiftUI

/// 展開卡片的分區開關。收起清單時仍保留筆數與逾期提示。
struct AgendaSectionHeader: View {
    let title: String
    let count: String
    var overdueCount = 0
    @Binding var isExpanded: Bool

    var body: some View {
        Button { isExpanded.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(title).fontWeight(.semibold)
                Spacer()
                if !isExpanded && overdueCount > 0 {
                    Text("逾期 \(overdueCount)").foregroundStyle(.red)
                }
                Text(count).foregroundStyle(.secondary)
            }
            .font(.system(size: 13))
            .frame(minHeight: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? "已展開" : "已收起")
        .help(isExpanded ? "收起\(title)" : "展開\(title)")
    }
}
