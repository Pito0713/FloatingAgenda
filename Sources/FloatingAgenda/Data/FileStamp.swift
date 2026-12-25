import Foundation

/// 用於判斷檔案是否變動或被替換。刻意忽略會被讀取本身改變的 atime。
struct FileStamp: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t
    let mode: mode_t
    let size: off_t
    let modified: Int
    let modifiedNanos: Int
    let changed: Int
    let changedNanos: Int

    init(_ value: stat) {
        device = value.st_dev
        inode = value.st_ino
        mode = value.st_mode
        size = value.st_size
        modified = value.st_mtimespec.tv_sec
        modifiedNanos = value.st_mtimespec.tv_nsec
        changed = value.st_ctimespec.tv_sec
        changedNanos = value.st_ctimespec.tv_nsec
    }
}
