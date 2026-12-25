import XCTest
import os
@testable import FloatingAgenda

/// 只用暫存目錄及注入的狀態，絕不執行 launchctl。
final class ScheduleStoreTests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScheduleStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func write(_ label: String, to file: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: ["Label": label],
                                                       format: .xml, options: 0)
        try data.write(to: file, options: .atomic)
    }

    func testOnlyReparsesChangedDefinitionsAndRemovesDeletedFiles() throws {
        let directory = try temporaryDirectory()
        let file = directory.appendingPathComponent("one.plist")
        try write("local.a", to: file)
        try write("other.vendor", to: directory.appendingPathComponent("vendor.plist"))
        var catalog = ScheduleCatalog(directory: directory)
        var reads = 0
        func readLabels() -> [String] {
            catalog.definitions { url in
                reads += 1
                return ScheduleStore.readPlist(url)
            }.map(\.label).sorted()
        }

        XCTAssertEqual(readLabels(), ["local.a"])
        XCTAssertEqual(readLabels(), ["local.a"])
        XCTAssertEqual(reads, 2)
        // 原子替換後即使大小、mtime 相同，仍需重新解析。
        let before = try file.resourceValues(forKeys: [.contentModificationDateKey])
        try write("local.b", to: file)
        try FileManager.default.setAttributes([.modificationDate: try XCTUnwrap(before.contentModificationDate)],
                                              ofItemAtPath: file.path)
        try write("local.c", to: directory.appendingPathComponent("two.plist"))
        XCTAssertEqual(readLabels(), ["local.b", "local.c"])
        XCTAssertEqual(reads, 4)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(readLabels(), ["local.c"])
        XCTAssertEqual(reads, 4)
    }

    func testReadFailureRetriesAndInvalidFilesNeverPublishStaleDefinitions() throws {
        let directory = try temporaryDirectory()
        let file = directory.appendingPathComponent("one.plist")
        try write("local.a", to: file)
        var catalog = ScheduleCatalog(directory: directory)
        XCTAssertTrue(catalog.definitions(read: { _ in nil }).isEmpty)
        XCTAssertEqual(catalog.definitions().first?.label, "local.a")
        try Data("broken".utf8).write(to: file)
        XCTAssertTrue(catalog.definitions().isEmpty)
        try Data(count: ScheduleStore.maxFileBytes + 1).write(to: file)
        XCTAssertTrue(catalog.definitions(read: { _ in XCTFail("超大檔案不該讀取"); return nil }).isEmpty)
        try write("local.b", to: file)
        XCTAssertEqual(catalog.definitions().first?.label, "local.b")
    }

    func testQueriesOnlyVisibleStatusesEvenWhenDefinitionsDoNotChange() throws {
        let directory = try temporaryDirectory()
        for i in 0..<6 { try write("local.\(i)", to: directory.appendingPathComponent("\(i).plist")) }
        var catalog = ScheduleCatalog(directory: directory)
        var queries = 0
        let demand = ScheduleDemand.visible(hidden: ["local.0", "local.1", "local.2"])
        for minute in 1...60 {
            let state = catalog.scan(now: Date(), demand: demand) { label in
                XCTAssertTrue(demand.includes(label))
                queries += 1
                return .running(pid: minute)
            }
            guard case .loaded(let items, 3) = state else { return XCTFail("缺少排程") }
            XCTAssertTrue(items.allSatisfy { $0.run == .running(pid: minute) })
        }
        XCTAssertEqual(queries, 180)
        _ = catalog.scan(now: Date(), demand: .none) { _ in XCTFail("待機不應查詢"); return .notLoaded }
    }

    @MainActor
    private func waitUntil(_ matches: () -> Bool) async throws {
        for _ in 0..<200 {
            if matches() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("未在時限內完成排程更新")
    }

    @MainActor
    func testSwitchesBetweenCardSettingsAndManualRefresh() async throws {
        let directory = try temporaryDirectory()
        for name in ["a", "b"] { try write("local.\(name)", to: directory.appendingPathComponent("\(name).plist")) }
        let calls = OSAllocatedUnfairLock(initialState: [String]())
        let store = ScheduleStore(directory: directory) { label in
            calls.withLock { $0.append(label) }
            return label == "local.b" ? .idle(lastExit: 1) : .running(pid: 42)
        }
        func ids() -> [String] {
            guard case .loaded(let items, _) = store.state else { return [] }
            return items.map(\.id)
        }
        let card = ScheduleDemand.visible(hidden: ["local.b"])
        store.refresh()
        store.setDemand(card)
        store.setDemand(card)
        try await waitUntil { ids() == ["local.a"] }
        XCTAssertEqual(calls.withLock { $0 }, ["local.a"])
        store.setDemand(.all)
        try await waitUntil { ids() == ["local.b", "local.a"] }
        store.setDemand(card)
        XCTAssertEqual(ids(), ["local.a"])
        XCTAssertEqual(calls.withLock { $0.count }, 3)
        store.setDemand(.none)
        store.refresh()
        store.refreshAll()
        try await waitUntil { ids() == ["local.b", "local.a"] }
        XCTAssertEqual(calls.withLock { $0.count }, 5)
        store.refresh()
        store.setDemand(.visible(hidden: ["local.a"]))
        XCTAssertEqual(store.state, .loading, "隱藏期間的舊狀態不能當成即時查詢結果")
        try await waitUntil { calls.withLock { $0.count } == 6 && ids() == ["local.b"] }
        XCTAssertEqual(calls.withLock { $0.last }, "local.b")
    }

    @MainActor
    func testOnlyLatestDemandRunsAfterInFlightQuery() async throws {
        let directory = try temporaryDirectory()
        for name in ["a", "b"] { try write("local.\(name)", to: directory.appendingPathComponent("\(name).plist")) }
        let calls = OSAllocatedUnfairLock(initialState: [String]())
        let gate = DispatchSemaphore(value: 0)
        let store = ScheduleStore(directory: directory) { label in
            let first = calls.withLock { history in
                history.append(label)
                return history.count == 1
            }
            if first { _ = gate.wait(timeout: .now() + 3) }
            return .running(pid: first ? 11 : 22)
        }
        store.setDemand(.visible(hidden: ["local.b"]))
        try await waitUntil { calls.withLock { !$0.isEmpty } }
        store.setDemand(.all)
        store.setDemand(.none)
        store.setDemand(.visible(hidden: ["local.a"]))
        store.refresh()
        XCTAssertEqual(calls.withLock { $0 }, ["local.a"])
        gate.signal()
        try await waitUntil {
            guard case .loaded(let items, 1) = store.state else { return false }
            return items.first?.id == "local.b" && items.first?.run == .running(pid: 22)
        }
        XCTAssertEqual(calls.withLock { $0 }, ["local.a", "local.b"])
    }
}
