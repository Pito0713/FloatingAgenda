import SwiftUI

/// raw value 會存進設定（`AppSettings.collapsedSections`），不要改名。
/// `schedules` 是卡片上的「工具」區（排程 ＋ 快速啟動）
enum CardSection: String, CaseIterable {
    case events, reminders, schedules, projects

    var symbol: String {
        switch self {
        case .events: "calendar"
        case .reminders: "checklist"
        case .schedules: "wrench.and.screwdriver"
        case .projects: "folder"
        }
    }
}

struct SectionTitle: View {
    @Environment(\.cardPalette) private var ink
    let section: CardSection
    let title: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: section.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ink.accent)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ink.title)
        }
    }
}

/// 整列皆可切換。收起清單時仍保留筆數與逾期提示。
struct AgendaSectionHeader: View {
    @Environment(\.cardPalette) private var ink
    let section: CardSection
    let title: String
    let count: String
    var overdueCount = 0
    @Binding var isExpanded: Bool

    var body: some View {
        Button { isExpanded.toggle() } label: {
            HStack(spacing: 7) {
                SectionTitle(section: section, title: title)
                Spacer(minLength: 2)
                if !isExpanded && overdueCount > 0 {
                    Text("逾期 \(overdueCount)").foregroundStyle(ink.urgent)
                }
                Text(count)
                    .monospacedDigit()
                    .foregroundStyle(ink.detail)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .foregroundStyle(ink.button)
                    .accessibilityHidden(true)
            }
            .font(.system(size: 12, weight: .medium))
            .frame(minHeight: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? "已展開" : "已收起")
        .help(isExpanded ? "收起\(title)" : "展開\(title)")
    }
}
