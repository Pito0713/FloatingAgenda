import AppKit
import Observation

/// 設定頁需要全部排程，卡片只需要未隱藏的項目。兩者都沒顯示時不做週期查詢。
enum ScheduleDemand: Equatable, Sendable {
    case none
    case visible(hidden: Set<String>)
    case all

    /// 畫面收窄不需要重查；新增需求時要補齊隱藏期間可能變動的狀態。
    func covers(_ other: ScheduleDemand) -> Bool {
        switch (self, other) {
        case (.all, _), (_, .none): true
        case let (.visible(hidden), .visible(newHidden)): hidden.isSubset(of: newHidden)
        default: false
        }
    }

    func includes(_ label: String) -> Bool {
        switch self {
        case .none: false
        case .visible(let hidden): !hidden.contains(label)
        case .all: true
        }
    }
}

/// 掃描 `~/Library/LaunchAgents/*.plist`，把 `local.` 開頭的排程變成 `ScheduleItem`。
///
/// ⚠️ **唯讀**：只列目錄、讀 plist、跑 `launchctl print`。
/// 不 load／unload／kickstart，也不碰 plist 與 log——規則同 `ProjectStore`。
@MainActor
@Observable
final class ScheduleStore {
    static let shared = ScheduleStore()

    private(set) var state: SectionState<ScheduleItem> = .loading

    /// LaunchAgent 的 plist 不可能這麼大
    nonisolated static let maxFileBytes = 64 * 1024

    /// 可注入是為了測試：測試指向自己建的暫存目錄，
    /// 並換掉 `launchctl`，**不會讀到使用者真正的排程**
    @ObservationIgnored private var catalog: ScheduleCatalog
    @ObservationIgnored private let runState: @Sendable (String) -> ScheduleRunState

    @ObservationIgnored private var demand: ScheduleDemand = .none
    @ObservationIgnored private var pending: ScheduleDemand?
    @ObservationIgnored nonisolated(unsafe) private var scanTask: Task<Void, Never>?

    init(directory: URL? = nil,
         runState: (@Sendable (String) -> ScheduleRunState)? = nil) {
        catalog = ScheduleCatalog(directory: directory ?? FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true))
        self.runState = runState ?? { Self.launchctlRunState(label: $0) }
    }

    deinit { scanTask?.cancel() }

    func setDemand(_ newDemand: ScheduleDemand) {
        guard newDemand != demand else { return }
        let previous = demand
        demand = newDemand
        guard newDemand != .none else {
            pending = nil
            scanTask?.cancel()
            return
        }
        // 長時間隱藏後不能先顯示舊 PID 或讓使用者點到已移除的排程。
        if previous == .none { state = .loading }
        if case .loaded(let items, _) = state {
            let visible = items.filter { newDemand.includes($0.id) }
            if visible.count != items.count { state = .loaded(items: visible, total: visible.count) }
            if scanTask == nil, previous.covers(newDemand) { return }
        }
        refresh()
    }

    func refresh() {
        guard demand != .none else { return }
        request(demand)
    }

    /// 手動刷新即使卡片收合也完整讀取一次，不改變之後的週期需求。
    func refreshAll() {
        catalog = ScheduleCatalog(directory: catalog.directory)
        request(.all)
    }

    private func request(_ scope: ScheduleDemand) {
        if let scanTask {
            pending = scope
            scanTask.cancel()
            return
        }
        let runState = self.runState
        scanTask = Task.detached(priority: .utility) { [weak self, catalog] in
            var updated = catalog
            let result = updated.scan(now: Date(), demand: scope, runState: runState)
            await self?.complete(result, catalog: updated)
        }
    }

    /// 每次最多一輪在跑。新請求取代舊世代，等當前 launchctl 結束才開始下一輪。
    private func complete(_ result: SectionState<ScheduleItem>, catalog: ScheduleCatalog) {
        scanTask = nil
        if let pending {
            self.pending = nil
            request(pending)
            return
        }
        guard !Task.isCancelled else { return }
        self.catalog = catalog
        if state != result { state = result }
    }

    // MARK: - 掃描

    nonisolated static func scan(directory: URL,
                                 now: Date,
                                 runState: (String) -> ScheduleRunState)
        -> SectionState<ScheduleItem> {
        var catalog = ScheduleCatalog(directory: directory)
        return catalog.scan(now: now, demand: .all, runState: runState)
    }

    /// 大小上限的作法同 `ProjectStore.read`：開一次檔、最多讀上限 + 1 個位元組
    nonisolated static func readPlist(_ url: URL) -> [String: Any]? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxFileBytes + 1),
              data.count <= maxFileBytes else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil))
            as? [String: Any]
    }

    /// `launchctl print gui/<uid>/<label>`。找不到服務時 launchctl 以非 0 結束
    nonisolated static func launchctlRunState(label: String) -> ScheduleRunState {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["print", "gui/\(getuid())/\(label)"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return .queryFailed
        }
        // 先讀完再等：輸出塞滿 pipe 緩衝區時，先 wait 會互相卡死
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationReason == .exit else { return .queryFailed }
        return LaunchSchedule.runState(exitCode: process.terminationStatus,
                                       output: String(decoding: data, as: UTF8.self))
    }
}

/// 選單列「排程點擊動作」選了一個檔案之後，要怎麼執行它。純函式，方便測試
enum ScheduleCommand {
    static func command(forFile url: URL,
                        isExecutable: (String) -> Bool = FileManager.default.isExecutableFile)
        -> [String] {
        let path = url.path
        switch url.pathExtension.lowercased() {
        case "py": return ["/usr/bin/python3", path]
        case "sh", "bash", "command": return ["/bin/bash", path]
        case "zsh": return ["/bin/zsh", path]
        // .app 也是資料夾，`isExecutableFile` 會回 true，要排在下面那條之前
        case "app": return ["/usr/bin/open", path]
        default:
            // 沒有副檔名的執行檔直接跑；其他（.html、.numbers…）交給預設的 App 打開
            return isExecutable(path) ? [path] : ["/usr/bin/open", path]
        }
    }

    /// 選單上顯示的簡短說明：選到的那個檔案的名稱
    static func summary(_ command: [String]) -> String {
        URL(fileURLWithPath: command.last ?? "").lastPathComponent
    }
}

/// 執行排程列的點擊指令（`AppSettings.scheduleOpenCommands`）。
///
/// **不等它結束**：`Process.run()` 送出去就回來，UI 不會卡住。
/// 失敗的提示由被呼叫的腳本自己處理（台股儀表板的 `open_dashboard.py` 會跳 macOS 通知），
/// 這裡只把結束碼記到 Console，不另外彈視窗
enum ScheduleCommandLauncher {
    static func run(_ command: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command[0])
        process.arguments = Array(command.dropFirst())
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { finished in
            if finished.terminationStatus != 0 {
                NSLog("排程點擊指令結束碼 \(finished.terminationStatus)：\(command.joined(separator: " "))")
            }
        }
        do {
            try process.run()
        } catch {
            NSLog("排程點擊指令無法執行：\(error.localizedDescription)")
        }
    }
}
