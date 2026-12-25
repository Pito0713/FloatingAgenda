import SwiftUI

/// 選單只保留日常操作。詳細設定由獨立視窗管理。
struct MenuBarView: View {
    var delegate: AppDelegate?
    var snapshotQuickLaunchItems: [QuickLaunchItem] = []

    private let settings = AppSettings.shared
    private let store = AgendaStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            visibilitySwitch
            Picker("顯示模式", selection: Binding(
                get: { delegate?.panelController?.displayMode ?? .full },
                set: { delegate?.panelController?.setDisplayMode($0) }
            )) {
                ForEach(DisplayMode.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            let items = delegate == nil ? snapshotQuickLaunchItems : settings.quickLaunchItems
            if !items.isEmpty {
                Menu("快速啟動") {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        Button(item.name) {
                            if delegate != nil { ScheduleCommandLauncher.run(item.command) }
                        }
                    }
                }
            }
            if store.eventSyncError != nil || store.copySyncError != nil {
                Button("同步失敗，查看詳細資料") { delegate?.showSettings(page: .sync) }
                    .buttonStyle(.plain)
                    .foregroundStyle(CardInk.urgent)
            }
            Divider()
            HStack(spacing: 8) {
                Button("設定…", systemImage: "gearshape") { delegate?.showSettings() }
                    .keyboardShortcut(",")
                Button("重新整理", systemImage: "arrow.clockwise") {
                    RefreshCoordinator.shared.update(.manual)
                }
                Spacer()
                Button("結束") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
                    .help("結束 FloatingAgenda")
            }
            .controlSize(.small)
        }
        .controlSize(.regular)
        .padding(14)
        .frame(width: 280, alignment: .leading)
    }

    private var visibilitySwitch: some View {
        Toggle(isOn: Binding(
            get: { delegate == nil || settings.panelVisible },
            set: { value in
                guard let delegate else { return }
                settings.panelVisible = value
                delegate.panelController?.setVisible(value)
            }
        )) {
            HStack(spacing: 7) {
                Image(systemName: "macwindow").foregroundStyle(CardInk.accent)
                Text("顯示懸浮窗").font(.system(size: 13, weight: .semibold))
                Spacer()
            }
        }
        .toggleStyle(.switch)
    }
}
