import SwiftUI

struct SyncSettings: View {
    private let settings = AppSettings.shared
    private let store = AgendaStore.shared
    @State private var revision = 0

    var body: some View {
        let _ = revision
        Section {
            Toggle("每天把行程轉成提醒", isOn: Binding(
                get: { settings.autoEventsToReminders },
                set: { enabled in
                    settings.autoEventsToReminders = enabled
                    if enabled { store.refresh() }
                    revision += 1
                }
            ))
            Button(store.eventSyncRunning ? "轉換中…" : "立即轉換今天的行程（覆蓋）…") {
                confirmConvertNow()
            }
            .disabled(store.eventSyncRunning)
            if let notice = store.eventSyncNotice { Text(notice).foregroundStyle(.secondary) }
            if let error = store.eventSyncError { Text(error).foregroundStyle(.red) }
        } header: {
            Text("行程轉提醒")
        } footer: {
            Text("每天早上 8:30 將今天的行程（含已結束的行程）加入「\(EventReminderSync.listTitle)」清單。手動轉換會先詢問是否覆蓋。")
        }
        Section {
            copyTargetRow
        } header: {
            Text("複製到其他行事曆")
        } footer: {
            Text("每天早上 8:30 複製今天的行程。選擇目標後，若已過 8:30 會立即檢查。只更新或刪除由此 App 建立的複本。")
        }
    }

    /// 覆蓋會刪掉使用者可能已經勾掉或改過的提醒，先確認
    private func confirmConvertNow() {
        let alert = NSAlert()
        alert.messageText = "立即轉換今天的行程？"
        alert.informativeText = "「\(EventReminderSync.listTitle)」清單裡今天已經轉過的提醒會被覆蓋：已完成或改過的會被刪掉，再從今天的所有行程（含已結束的）重新建立。其他天的提醒與你自己建的提醒不受影響。"
        alert.addButton(withTitle: "覆蓋並轉換")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.convertEventsToRemindersNow()
    }

    /// 每天把今天的行程複製到另一個行事曆（通常是 Google）。選「不複製」就是關閉
    @ViewBuilder
    private var copyTargetRow: some View {
        let targets = store.copyTargetCalendars
        let selected = settings.eventCopyTargetCalendarID
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("每天複製行程到")
                Spacer()
                Picker("", selection: Binding<String?>(
                    get: { selected },
                    set: { newValue in
                        settings.eventCopyTargetCalendarID = newValue
                        // 換目標就重新算「今天跑過沒」，選好立刻檢查一次（未到 8:30 會自己跳過）
                        settings.lastEventCopyDay = nil
                        if newValue != nil { store.refresh() }
                        revision += 1
                    }
                )) {
                    Text("不複製").tag(String?.none)
                    // 選過的行事曆暫時讀不到（帳號離線）也要留著，否則 Picker 會顯示空白
                    if let selected, !targets.contains(where: { $0.id == selected }) {
                        Text("（找不到的行事曆）").tag(String?.some(selected))
                    }
                    ForEach(targets) { info in
                        Text("\(info.title)（\(info.sourceTitle)）").tag(String?.some(info.id))
                    }
                }
                .labelsHidden()
                .accessibilityLabel("目標行事曆")
            }

            if selected != nil {
                Button("立即複製今天的行程") { store.copyEventsNow(); revision += 1 }
            }
            if let notice = store.copySyncNotice {
                Text(notice).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let error = store.copySyncError {
                Text(error).font(.system(size: 11)).foregroundStyle(.red)
            }
        }
    }
}
