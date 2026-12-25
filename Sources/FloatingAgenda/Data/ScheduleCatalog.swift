import Foundation

/// 只在有需求時列舉目錄，保留未變動的定義。以檔案為鍵，不能假設檔名等於 Label。
struct ScheduleCatalog: Sendable {
    private struct Entry: Sendable {
        let stamp: FileStamp
        /// 有效但不是 local. 的 plist 也記下，免得每分鐘重解系統或其他 App 的設定。
        let definition: ScheduleDefinition?
    }

    let directory: URL
    private var entries: [URL: Entry] = [:]

    init(directory: URL) {
        self.directory = directory
    }

    mutating func definitions(read: (URL) -> [String: Any]? = ScheduleStore.readPlist)
        -> [ScheduleDefinition] {
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        } catch {
            // 沒有 LaunchAgents 目錄時沿用舊行為，卡片不顯示排程。
            entries.removeAll()
            return []
        }

        var current: [URL: Entry] = [:]
        for file in files where file.pathExtension == "plist" {
            guard !Task.isCancelled else { return [] }
            var info = stat()
            guard stat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_size <= ScheduleStore.maxFileBytes else { continue }
            let stamp = FileStamp(info)
            if let entry = entries[file], entry.stamp == stamp {
                current[file] = entry
            } else if let plist = read(file) {
                // 讀取失敗不放進快取，下輪即使 metadata 相同也會再嘗試。
                let definition = LaunchSchedule.parse(plist: plist, plistURL: file)
                current[file] = Entry(stamp: stamp, definition: definition)
            }
        }
        entries = current
        return current.values.compactMap(\.definition)
    }

    /// 即使 plist 沒變，可見排程的 PID 與結束代碼仍須重查。
    mutating func scan(now: Date, demand: ScheduleDemand,
                       runState: (String) -> ScheduleRunState) -> SectionState<ScheduleItem> {
        guard demand != .none else { return .loaded(items: [], total: 0) }
        var items: [ScheduleItem] = []
        for definition in definitions() where demand.includes(definition.label) {
            if Task.isCancelled { break }
            items.append(definition.item(run: runState(definition.label)))
        }
        return .loaded(items: LaunchSchedule.sorted(items, now: now), total: items.count)
    }
}
