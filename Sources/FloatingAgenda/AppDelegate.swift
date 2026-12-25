import AppKit

/// 建立 PanelController 並依設定決定要不要顯示面板。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var panelController: PanelController?

    private var settingsWindow: SettingsWindow?

    func showSettings(page: SettingsPage? = nil) {
        guard let panelController else { return }
        let window = settingsWindow ?? SettingsWindow(panel: panelController)
        window.navigation.onSchedulesVisible = RefreshCoordinator.shared.setScheduleSettingsVisible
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
        let coordinator = RefreshCoordinator.shared
        controller.onScheduleDemand = coordinator.setPanelDemand
        coordinator.start()
        controller.setVisible(AppSettings.shared.panelVisible)

        // 先開始分鐘校正和檔案監聽，避免系統權限對話框擋住其他來源。
        ProjectStore.shared.start()
        Task { await AgendaStore.shared.start() }
    }
}
