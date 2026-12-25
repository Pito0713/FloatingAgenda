import CoreServices
import Foundation

/// 監看兩個資料夾而非個別檔案，原子替換或新專案都能收到。事件只用來觸發重讀，
/// 任何從磁碟讀取的路徑仍由 ProjectStore 掃描決定。
final class ProjectFileObserver {
    private let stream: FSEventStreamRef

    /// 由 FSEvents 保管 callback，確保 invalidate 前已排入佇列的事件不會用到釋放過的指標。
    private final class Handler {
        let changed: @MainActor (Bool) -> Void
        init(_ changed: @escaping @MainActor (Bool) -> Void) { self.changed = changed }
    }

    init?(roots: [URL], changed: @escaping @MainActor (_ rootChanged: Bool) -> Void) {
        let handler = Handler(changed)
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(handler).toOpaque(),
            retain: { pointer in
                guard let pointer else { return nil }
                return UnsafeRawPointer(Unmanaged<Handler>.fromOpaque(pointer).retain().toOpaque())
            },
            release: { pointer in
                if let pointer { Unmanaged<Handler>.fromOpaque(pointer).release() }
            }, copyDescription: nil)
        let options = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
        let paths = roots.map { $0.resolvingSymlinksInPath().path }
        // 100 ms 由系統合併一批事件，無須另開高頻計時器。
        let created = withExtendedLifetime(handler) {
            FSEventStreamCreate(nil, Self.callback, &context, paths as CFArray,
                                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1,
                                FSEventStreamCreateFlags(options))
        }
        guard let created else { return nil }
        FSEventStreamSetDispatchQueue(created, .main)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return nil
        }
        stream = created
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    private static let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
        guard let info else { return }
        let names = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
        let handler = Unmanaged<Handler>.fromOpaque(info).takeUnretainedValue()
        let rootChanged = (0..<count).contains { Int(flags[$0]) & kFSEventStreamEventFlagRootChanged != 0 }
        guard rootChanged || (0..<count).contains(where: {
            needsScan(path: String(cString: names[$0]), flags: Int(flags[$0]))
        }) else { return }
        // 等 callback 結束才可能替換 stream。
        DispatchQueue.main.async { handler.changed(rootChanged) }
    }

    static func needsScan(path: String, flags: Int) -> Bool {
        // MustScanSubDirs 包含使用者端及核心遺失事件的情況。整個專案目錄可能被搬入或搬出。
        if flags & kFSEventStreamEventFlagMustScanSubDirs != 0 { return true }
        if flags & kFSEventStreamEventFlagItemIsDir != 0 {
            // 新建空資料夾不影響內容，且 FSEvents 可能重送啟動前建立根目錄的事件。
            let changed = kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagItemRenamed
                | kFSEventStreamEventFlagItemChangeOwner | kFSEventStreamEventFlagItemInodeMetaMod
            return flags & changed != 0
        }
        return path.hasSuffix("/latest.md") || path.hasSuffix("/status.json")
    }
}

/// 分鐘校正只列舉與讀取 metadata。快照取於掃描之前，掃描期間的變更仍能在下輪被偵測。
struct ProjectFileSnapshot: Equatable, Sendable {
    private let timeZone = TimeZone.current
    private var files: [URL: FileStamp] = [:]

    init?(root: URL, reviewRoot: URL?) {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        else { return nil }
        guard record(root) else { return nil }
        if let reviewRoot, !record(reviewRoot) { return nil }
        for entry in entries {
            guard let isDirectory = try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory
            else { return nil }
            guard isDirectory else { continue }
            guard record(entry), record(entry.appendingPathComponent("latest.md", isDirectory: false))
            else { return nil }
            if let reviewRoot {
                let file = ReviewStatusParser.url(for: entry.lastPathComponent, root: reviewRoot)
                guard record(file) else { return nil }
            }
        }
    }

    /// 缺檔是正常狀態。權限不足等不確定情形禁用快照，下次仍須重試。
    private mutating func record(_ url: URL) -> Bool {
        var value = stat()
        guard lstat(url.path, &value) == 0 else { return errno == ENOENT }
        files[url] = FileStamp(value)
        return true
    }
}
