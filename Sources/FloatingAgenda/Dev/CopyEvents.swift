import AppKit
import EventKit
import Foundation

/// `--copy-events`：手動跑一次「今天的行程 → 選定的行事曆（通常是 Google）」。
/// ⚠️ 不加 `--dry-run` 會**真的寫入**行事曆。
@MainActor
enum CopyEvents {
    static func run(dryRun: Bool) async -> Int32 {
        _ = NSApplication.shared
        do {
            let result = try EventKitEventCopySync(store: EKEventStore(), settings: .shared).run(dryRun: dryRun)
            let p = result.plan
            let verb = dryRun ? "將" : "已"
            print("\(verb)在「\(result.targetTitle)」新增 \(p.create.count)、更新 \(p.update.count)、刪除 \(p.delete.count) 筆")
            let time = DateFormatter()
            time.dateFormat = "HH:mm"
            for copy in p.create { print("  + [\(copy.isAllDay ? "整天" : time.string(from: copy.start))]　\(copy.title)") }
            for (_, copy) in p.update { print("  ~ [\(copy.isAllDay ? "整天" : time.string(from: copy.start))]　\(copy.title)") }
            return 0
        } catch {
            FileHandle.standardError.write(Data("❌ \(error.localizedDescription)\n".utf8))
            return 1
        }
    }
}
