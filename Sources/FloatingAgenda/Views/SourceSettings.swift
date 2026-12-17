import SwiftUI

struct SourceSettings: View {
    private let store = AgendaStore.shared

    var body: some View {
        Section {
            rows(store.calendars, setHidden: store.setCalendarHidden)
        } header: {
            Text("行事曆")
        } footer: {
            Text("取消勾選的行事曆會從卡片隱藏，也不會用於行程轉提醒或複製。")
        }
        Section("提醒事項清單") {
            rows(store.reminderLists, setHidden: store.setReminderListHidden)
        }
    }

    @ViewBuilder private func rows(_ items: [CalendarInfo],
                                   setHidden: @escaping (String, Bool) -> Void) -> some View {
        let sources = groups(of: items)
        if sources.isEmpty {
            Text("沒有可用的項目，請檢查系統的存取權限。").foregroundStyle(.secondary)
        }
        ForEach(sources) { group in
            VStack(alignment: .leading, spacing: 10) {
                Text(group.source).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                ForEach(group.items) { item in
                    Toggle(isOn: Binding(get: { !item.isHidden },
                                         set: { setHidden(item.id, !$0) })) {
                        HStack {
                            Circle().fill(Color(nsColor: item.color)).frame(width: 8, height: 8)
                            Text(item.title)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private struct SourceGroup: Identifiable {
        let source: String
        let items: [CalendarInfo]
        var id: String { source }
    }

    /// 同名的行事曆（實測有兩個同名）必須用 id 當次要排序鍵：
    /// `sorted` 在 Swift 沒有穩定性保證，否則每次重讀後兩者可能互換位置，
    /// 使用者就會切到錯的那一個
    private static func byTitleThenID(_ lhs: CalendarInfo, _ rhs: CalendarInfo) -> Bool {
        switch lhs.title.localizedStandardCompare(rhs.title) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return lhs.id < rhs.id
        }
    }

    /// 照來源分組，來源與名稱都用在地化比較排序（不要用 ASCII 序，
    /// 否則 `user-b@example.com` 會排在 `iCloud` 前面）
    private func groups(of items: [CalendarInfo]) -> [SourceGroup] {
        Dictionary(grouping: items, by: \.sourceTitle)
            .map { source, items in
                SourceGroup(source: source,
                            items: items.sorted(by: Self.byTitleThenID))
            }
            .sorted { $0.source.localizedStandardCompare($1.source) == .orderedAscending }
    }
}
