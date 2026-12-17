import AppKit

/// 建立 PanelController 並依設定決定要不要顯示面板。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var panelController: PanelController?

    private var settingsWindow: SettingsWindow?

    func showSettings(page: SettingsPage? = nil) {
        guard let panelController else { return }
        let window = settingsWindow ?? SettingsWindow(panel: panelController)
        settingsWindow = window
        if let page { window.navigation.page = page }
        // 選單關閉後再啟用 accessory App，鍵盤焦點只交給一般設定視窗。
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = PanelController()
        panelController = controller
        controller.setVisible(AppSettings.shared.panelVisible)

        // 權限請求與第一次讀取；之後由 AgendaStore 自己監聽變更
        Task { await AgendaStore.shared.start() }
        // 專案進度：唯讀掃描 ~/.agent-sessions，60 秒重讀（M9 計畫 §5.2）
        ProjectStore.shared.start()
        // 自己設的 launchd 排程：唯讀，60 秒重讀
        ScheduleStore.shared.start()
    }
}
