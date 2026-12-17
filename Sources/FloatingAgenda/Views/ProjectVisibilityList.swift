import SwiftUI

/// 使用資料夾 ID 勾選，專案狀態改變時仍照資料夾名稱排列。
struct ProjectVisibilityList: View {
    let store: ProjectStore
    let settings: AppSettings
    @State private var query = ""

    var body: some View {
        let projects = store.allProjects
        let hidden = store.hiddenIDs
        let count = projects.count { !hidden.contains($0.id) }
        let matches = Self.matches(projects, query: query)
        Section {
            if projects.isEmpty {
                Text(ProjectTicker.statusNote(for: store.state) ?? "目前沒有專案")
                    .foregroundStyle(.secondary)
            } else {
                TextField("搜尋專案名稱或資料夾", text: $query)
                    .textFieldStyle(.roundedBorder)
                if matches.isEmpty { Text("找不到符合的專案").foregroundStyle(.secondary) }
                ForEach(matches) { project in
                    Toggle(isOn: visibility(for: project.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(project.id)
                            if project.name != project.id {
                                Text(project.name).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
        } header: {
            Text("選擇專案（\(count)/\(projects.count)）")
        } footer: {
            Text("只有勾選的專案會出現在卡片和角色泡泡，也會影響角色心情與選單列狀態。")
        }
    }

    static func matches(_ items: [ProjectItem], query: String) -> [ProjectItem] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter {
            term.isEmpty || $0.id.localizedStandardContains(term) || $0.name.localizedStandardContains(term)
        }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    func visibility(for id: String) -> Binding<Bool> {
        return Binding(
            get: { !store.hiddenIDs.contains(id) },
            set: { visible in
                // 連續勾選時從最新值更新，保留暫時讀不到的專案偏好。
                var hidden = store.hiddenIDs
                if visible { hidden.remove(id) } else { hidden.insert(id) }
                settings.hiddenProjectIDs = hidden
                store.setHiddenIDs(hidden)
            }
        )
    }
}
