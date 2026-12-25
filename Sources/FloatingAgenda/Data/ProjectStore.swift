import Foundation
import Observation

/// 掃描 `~/.agent-sessions/*/latest.md`，把各專案的交接進度變成 `ProjectItem`。
///
/// ⚠️ **唯讀**：這個型別只會列目錄與讀檔，不含任何 `write`、`createFile`、
/// `removeItem`、`moveItem`（M9 計畫 §8 的紅線，§7.1 會用 grep 稽核）。
///
/// **一個誠實的例外**：讀檔會讓系統更新該檔案的 **atime（最後存取時間）**。
/// 2026-09-22 在本機 APFS 實測確認 `cat` 一次就會讓 atime 前進，這是檔案系統行為，
/// macOS 沒有 `O_NOATIME` 可以避免。唯一「修掉」的方法是讀完用 `utimensat` 把 atime 寫回去，
/// 但那本身就是對 metadata 的寫入，比問題更糟，所以**刻意不做**。
/// 內容、mtime、大小、權限都不會被改動，`ProjectStoreTests` 有對應的斷言。
@MainActor
@Observable
final class ProjectStore {
    static let shared: ProjectStore = {
        let store = ProjectStore()
        store.hiddenIDs = AppSettings.shared.hiddenProjectIDs
        return store
    }()

    /// 選單必須能重新勾選已隱藏的專案。卡片、角色泡泡與狀態圖示只讀篩選後的 state。
    private(set) var allProjects: [ProjectItem] = []
    private(set) var hiddenIDs: Set<String> = []

    private(set) var state: SectionState<ProjectItem> = .loading

    /// 交接文件不可能這麼大。超過就略過那一份，避免把別的東西誤當成交接文件整份讀進記憶體
    nonisolated static let maxFileBytes = 256 * 1024

    /// 可注入是為了測試：測試一律指向 `temporaryDirectory` 底下自己建的樹，
    /// **不會讀到使用者真正的 `~/.agent-sessions`**
    @ObservationIgnored private let root: URL

    /// 掃描動作本身也可注入。抽這道縫只為了一件事：讓「舊結果不得覆蓋新結果」的
    /// 世代守衛能被**確定性地**測到——測試可以讓第一次掃描卡住、第二次先回來，
    /// 再放行第一次。用真實檔案系統無法穩定製造這個時序（codex 2026-09-22 指出
    /// 這條守衛原本沒有任何測試覆蓋）。沿用 `ReminderWriter` 的同一套注入模式
    @ObservationIgnored private let scanner: (@Sendable (URL) -> SectionState<ProjectItem>)?

    @ObservationIgnored private let reviewRoot: URL?
    @ObservationIgnored private var observer: ProjectFileObserver?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var snapshot: ProjectFileSnapshot?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var scanning = false
    @ObservationIgnored private var needsRescan = false

    /// 自訂測試根目錄時不碰真實的 review 目錄。
    init(root: URL? = nil,
         reviewRoot: URL? = nil,
         scanner: (@Sendable (URL) -> SectionState<ProjectItem>)? = nil) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.root = root ?? home.appendingPathComponent(".agent-sessions", isDirectory: true)
        let reviews = reviewRoot ?? (root == nil ?
            home.appendingPathComponent(".agent-reports/project-review", isDirectory: true) : nil)
        self.reviewRoot = reviews
        self.scanner = scanner
    }

    func start() {
        guard !started else { return }
        started = true
        observeFiles()
        refresh()
    }

    private func observeFiles() {
        observer = ProjectFileObserver(roots: [root, reviewRoot].compactMap { $0 }) { [weak self] rootChanged in
            guard let self else { return }
            if rootChanged { self.observeFiles() }
            self.filesChanged()
        }
    }

    /// 通知最多只有一輪在途，期間再次變動就在結束時補掃一次。
    func filesChanged() {
        if scanning { needsRescan = true } else { refresh() }
    }

    /// 共用分鐘節拍的漏報保護。監看建不起來就保留原有完整重讀，並於下輪再嘗試。
    func reconcile() {
        guard !scanning else { return }
        if observer == nil {
            if started { observeFiles() }
            refresh()
        } else {
            beginScan(previous: snapshot)
        }
    }

    /// 手動重讀或喚醒時無條件重掃，世代守衛避免被較舊的讀取結果覆蓋。
    func refresh() {
        beginScan(previous: nil)
    }

    private func beginScan(previous: ProjectFileSnapshot?) {
        generation += 1
        scanning = true
        needsRescan = false
        let generation = self.generation
        let root = self.root
        let reviewRoot = self.reviewRoot
        let scanner = self.scanner
        Task.detached(priority: .utility) { [weak self] in
            let current = ProjectFileSnapshot(root: root, reviewRoot: reviewRoot)
            if let current, current == previous {
                await self?.finishScan(generation, current: current, result: nil)
                return
            }
            var complete = true
            let result = scanner?(root) ?? Self.scan(root: root, reviewRoot: reviewRoot) {
                complete = false
            }
            // 暫時讀不到的檔案可能在 metadata 未變時恢復，不能把缺項固定成新快照。
            await self?.finishScan(generation, current: complete ? current : nil, result: result)
        }
    }

    private func finishScan(_ generation: Int, current: ProjectFileSnapshot?,
                            result: SectionState<ProjectItem>?) {
        guard self.generation == generation else { return }
        scanning = false
        if let result {
            applyScan(result)
            if case .loaded = result { snapshot = current } else { snapshot = nil }
        }
        if needsRescan { refresh() }
    }

    private func applyScan(_ result: SectionState<ProjectItem>) {
        if case .loaded(let items, _) = result {
            if case .loaded = state, allProjects == items { return }
            allProjects = items
            publishVisibleProjects()
        } else if state != result {
            allProjects = []
            state = result
        }
    }

    /// 設定由選單保存。改顯示範圍只更新記憶體中的結果，不重新掃磁碟。
    func setHiddenIDs(_ ids: Set<String>) {
        guard hiddenIDs != ids else { return }
        hiddenIDs = ids
        if case .loaded = state { publishVisibleProjects() }
    }

    private func publishVisibleProjects() {
        let hidden = hiddenIDs
        let visible = hidden.isEmpty ? allProjects : allProjects.filter { !hidden.contains($0.id) }
        let next = SectionState.loaded(items: visible, total: visible.count)
        if state != next { state = next }
    }

    // MARK: - 掃描

    /// `nonisolated` 是刻意標出來的：這個方法在背景執行緒跑。
    /// 不標的話它會繼承 `@MainActor`，宣告與實際執行環境不符（M2 踩過同一個坑）。
    ///
    /// 不標 `private` 是為了讓測試直接驗掃描結果，不必輪詢非同步狀態。
    /// `reviewRoot` 是 nil 就不讀 review 狀態——測試預設走這條，不會讀到使用者真正的報告
    nonisolated static func scan(root: URL, reviewRoot: URL? = nil,
                                 onReadFailure: () -> Void = {}) -> SectionState<ProjectItem> {
        let manager = FileManager.default

        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: root.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return .failed("找不到 ~/.agent-sessions")
        }

        let entries: [URL]
        do {
            entries = try manager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles])
        } catch {
            return .failed("讀取失敗：\(error.localizedDescription)")
        }

        var items: [ProjectItem] = []
        for entry in entries {
            // 第一層只看資料夾：`README.md`、`registry.tsv`、`hook.log` 不是專案
            guard let directory = try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory else {
                onReadFailure()
                continue
            }
            guard directory, var item = read(directory: entry, onReadFailure: onReadFailure) else { continue }
            if let reviewRoot {
                item.review = ReviewStatusParser.read(projectID: item.id, root: reviewRoot,
                                                      onReadFailure: onReadFailure)
            }
            items.append(item)
        }

        items.sort(by: order)
        return .loaded(items: items, total: items.count)
    }

    nonisolated static func read(directory: URL, onReadFailure: () -> Void = {}) -> ProjectItem? {
        let file = directory.appendingPathComponent("latest.md", isDirectory: false)
        guard let data = ProjectDocument.read(file, limit: maxFileBytes, onReadFailure: onReadFailure)
        else { return nil }
        // 交接文件應該是 UTF-8；真的壞了也不要整個專案消失，改用寬鬆解碼
        let text = String(data: data, encoding: .utf8)
            ?? String(decoding: data, as: UTF8.self)

        return SessionParser.parse(directoryName: directory.lastPathComponent,
                                   text: text,
                                   fileURL: file)
    }

    /// 有卡住的點 → 🔴 → 🟡 → 🟢 → 其他；同一級照「最後更新」由新到舊（§4.5）。
    /// 最後用 id 決勝：`sort` 在 Swift 沒有穩定性保證，少了這一項，
    /// 同級同時間的兩個專案會在每次重讀後互換位置
    nonisolated static func order(_ lhs: ProjectItem, _ rhs: ProjectItem) -> Bool {
        if lhs.sortRank != rhs.sortRank { return lhs.sortRank < rhs.sortRank }
        switch (lhs.updated, rhs.updated) {
        case let (left?, right?) where left != right: return left > right
        case (nil, .some): return false   // 沒有時間的排後面
        case (.some, nil): return true
        default: break
        }
        return lhs.id < rhs.id
    }
}

/// 交接與 review 共用單次開檔、最多讀上限加一個位元組的保護。缺檔、格式錯誤或
/// 超大檔案要等檔案改變才重讀。其他 I/O 錯誤則讓下輪即使 metadata 相同仍能恢復。
enum ProjectDocument {
    static func read(_ file: URL, limit: Int, onReadFailure: () -> Void) -> Data? {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            if errno != ENOENT && errno != ELOOP { onReadFailure() }
            return nil
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            onReadFailure()
            return nil
        }
        guard info.st_mode & S_IFMT == S_IFREG else { return nil }
        do {
            guard let data = try handle.read(upToCount: limit + 1), data.count <= limit else { return nil }
            return data
        } catch {
            onReadFailure()
            return nil
        }
    }
}
