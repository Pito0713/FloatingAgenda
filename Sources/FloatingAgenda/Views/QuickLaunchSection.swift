import SwiftUI

/// 設定視窗的「快速啟動」區塊（使用者 2026-10-27 要求）：點一下就啟動常用工具。
///
/// 跟「排程點擊動作」分開：那邊綁的是 launchd `local.*` 排程，這裡放的是沒有排程的工具。
/// 只能**選一個檔案**新增，不提供自由輸入的指令列，理由同排程點擊動作——
/// 選單不要變成一個可以跑任意 shell 字串的地方。
///
/// 本身不讀寫設定：項目與增刪由 `SettingsView` 傳進來，`--snapshot` 才能用假資料渲染
struct QuickLaunchSection: View {
    var items: [QuickLaunchItem]
    var onRun: (QuickLaunchItem) -> Void = { _ in }
    var onAdd: (QuickLaunchItem) -> Void = { _ in }
    var onRemove: (Int) -> Void = { _ in }

    var body: some View {
        // 同一個檔案可以加兩次，名稱也可能重複，只有位置是唯一的。
        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
            HStack {
                Button { onRun(item) } label: {
                    Label(item.name, systemImage: "play.fill")
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.borderless)
                .help("執行：\(item.command.joined(separator: " "))")
                Spacer()
                Button("移除") { onRemove(index) }
                    .accessibilityLabel("移除\(item.name)")
            }
        }
        Button("新增…", systemImage: "plus") { chooseFile() }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "選擇要加進快速啟動的檔案"
        panel.message = ".command 會在終端機視窗執行；.py／.sh 在背景執行；其他檔案用預設的 App 打開"
        panel.prompt = "新增"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        // accessory App 不先 activate 的話，選檔視窗會開在其他 App 後面
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        onAdd(QuickLaunchItem(name: QuickLaunchCommand.defaultName(forFile: url),
                              command: QuickLaunchCommand.command(forFile: url)))
    }
}
