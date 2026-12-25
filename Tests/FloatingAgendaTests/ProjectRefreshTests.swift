import CoreServices
import os
import SwiftUI
import XCTest
@testable import FloatingAgenda

@MainActor
final class ProjectRefreshTests: XCTestCase {
    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func document(_ name: String) -> Data {
        Data(("# \(name)\n> 狀態：🟢\n## 進行中\n- [ ] check\n## 備註\n" + String(repeating: "a", count: 2900)).utf8)
    }

    func testSnapshotTracksAddReplaceReviewAndRemoval() throws {
        let root = try makeRoot()
        let reviews = try makeRoot()
        func snapshot() throws -> ProjectFileSnapshot {
            try XCTUnwrap(ProjectFileSnapshot(root: root, reviewRoot: reviews))
        }
        let empty = try snapshot()
        let folder = root.appendingPathComponent("one")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("latest.md")
        try document("a").write(to: file)
        let original = try snapshot()
        XCTAssertNotEqual(empty, original)
        _ = ProjectStore.scan(root: root)
        XCTAssertEqual(original, try snapshot(), "讀取造成的 atime 變化不該觸發重掃")
        try document("b").write(to: file, options: .atomic)
        let replaced = try snapshot()
        XCTAssertNotEqual(original, replaced)
        let report = ReviewStatusParser.url(for: "one", root: reviews)
        try FileManager.default.createDirectory(at: report.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: report)
        let reviewed = try snapshot()
        XCTAssertNotEqual(replaced, reviewed)
        try FileManager.default.removeItem(at: file)
        XCTAssertNotEqual(reviewed, try snapshot())
    }

    func testOnlyRelevantChangesAndDroppedEventsTriggerRescan() {
        XCTAssertTrue(ProjectFileObserver.needsScan(path: "/a/latest.md", flags: 0))
        XCTAssertTrue(ProjectFileObserver.needsScan(path: "/a/status.json", flags: 0))
        XCTAssertFalse(ProjectFileObserver.needsScan(path: "/a/log.txt", flags: 0))
        XCTAssertTrue(ProjectFileObserver.needsScan(path: "/a", flags: kFSEventStreamEventFlagMustScanSubDirs))
        XCTAssertTrue(ProjectFileObserver.needsScan(path: "/a", flags:
            kFSEventStreamEventFlagItemIsDir | kFSEventStreamEventFlagItemRenamed))
    }

    func testNoReparseWhenUnchangedAndManualRefreshStillWorks() async throws {
        let root = try makeRoot()
        let scans = OSAllocatedUnfairLock(initialState: 0)
        let store = ProjectStore(root: root) { _ in
            scans.withLock { $0 += 1 }
            return .loaded(items: [], total: 0)
        }
        store.start()
        try await waitFor { store.state == .loaded(items: [], total: 0) }
        try await Task.sleep(for: .milliseconds(200))
        let before = scans.withLock { $0 }
        for _ in 0..<5 {
            store.reconcile()
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertEqual(scans.withLock { $0 }, before)
        store.refresh()
        try await waitFor { scans.withLock { $0 } == before + 1 }
    }

    func testLocalTimestampTracksTimeZoneChanges() throws {
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let east = try XCTUnwrap(TimeZone(secondsFromGMT: 7200))
        let first = try XCTUnwrap(SessionParser.updatedDate(from: "2026-12-23 09:30", timeZone: utc))
        let next = try XCTUnwrap(SessionParser.updatedDate(from: "2026-12-23T09:30", timeZone: east))
        XCTAssertEqual(first.timeIntervalSince(next), 7200)
        XCTAssertNil(SessionParser.updatedDate(from: "2026-02-30 09:30", timeZone: utc))
    }

    func testBurstDuringScanQueuesOnlyOneFollowUp() async throws {
        let gate = DispatchSemaphore(value: 0)
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let store = ProjectStore(root: try makeRoot()) { _ in
            let number = calls.withLock { $0 += 1; return $0 }
            if number == 1 { XCTAssertEqual(gate.wait(timeout: .now() + 5), .success) }
            return .loaded(items: [], total: 0)
        }
        store.filesChanged()
        try await waitFor { calls.withLock { $0 } == 1 }
        for _ in 0..<100 { store.filesChanged() }
        gate.signal()
        try await waitFor { calls.withLock { $0 } >= 2 }
        XCTAssertEqual(calls.withLock { $0 }, 2)
    }

    func testLiveReviewUpdateAndProjectRemoval() async throws {
        let root = try makeRoot()
        let reviews = try makeRoot()
        let project = root.appendingPathComponent("one")
        let report = ReviewStatusParser.url(for: "one", root: reviews)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: report.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try document("one").write(to: project.appendingPathComponent("latest.md"))
        let store = ProjectStore(root: root, reviewRoot: reviews)
        store.start()
        try await waitFor { store.allProjects.count == 1 }
        let json = #"{"overall":"warn","ranAt":"2026-12-23T10:30:08+08:00"}"#
        try Data(json.utf8).write(to: report, options: .atomic)
        try await waitFor { store.allProjects.first?.review?.overall == .warn }
        try FileManager.default.removeItem(at: project)
        try await waitFor { store.allProjects.isEmpty }
    }

    private func waitFor(_ check: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !check() {
            guard ContinuousClock.now < deadline else { throw CocoaError(.fileReadUnknown) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private struct Card: View {
        let store: ProjectStore
        var body: some View {
            WidgetView(eventsState: .loaded(items: [], total: 0),
                       remindersState: .loaded(items: [], total: 0),
                       background: .opaque, now: Fixture.date(2026, 12, 23),
                       projectsState: store.state)
                .fixedSize()
        }
    }

    private func pixels(_ view: NSView) throws -> Data {
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let bytes = try XCTUnwrap(bitmap.bitmapData)
        return Data(bytes: bytes, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
    }

    /// 端點是 NSHostingView 繪製完成，包含原始像素回讀，不含 WindowServer 合成。
    /// FLOATING_PERF_SAMPLES=100 swift test -c release --filter ProjectRefreshTests
    func testLiveChangesReachRenderedCard() async throws {
        guard NSScreen.main != nil else { throw XCTSkip("實窗繪圖需要圖形工作階段") }
        let root = try makeRoot()
        let reviews = try makeRoot()
        for id in 0..<10 {
            let folder = root.appendingPathComponent("p\(id)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try document("Original").write(to: folder.appendingPathComponent("latest.md"))
        }
        let file = root.appendingPathComponent("p0/latest.md")
        let store = ProjectStore(root: root, reviewRoot: reviews)
        store.start()
        try await waitFor { store.allProjects.count == 10 }
        let view = NSHostingView(rootView: Card(store: store))
        let window = FloatingPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize))
        window.contentView = view
        defer { window.contentView = nil }
        _ = try pixels(view)
        try await Task.sleep(for: .milliseconds(150))
        let initial = try pixels(view)
        var reference: Data?
        let count = Int(ProcessInfo.processInfo.environment["FLOATING_PERF_SAMPLES"] ?? "") ?? 2
        var samples: [Double] = []
        for i in 0..<min(max(count, 2), 1000) {
            let changed = i.isMultiple(of: 2)
            let expected = changed ? "Updated" : "Original"
            let start = DispatchTime.now().uptimeNanoseconds
            try document(expected).write(to: file, options: changed ? .atomic : [])
            try await waitFor { store.allProjects.first?.name == expected }
            let image = try pixels(view)
            samples.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
            if changed && reference == nil { reference = image }
            XCTAssertNotEqual(reference, initial)
            XCTAssertEqual(image, changed ? reference : initial)
            try await Task.sleep(for: .milliseconds(60 + (i * 37) % 170))
        }
        samples.sort()
        print("project card n=\(samples.count) p50=\(samples[(samples.count - 1)/2]) ms p95=\(samples[Int(ceil(Double(samples.count)*0.95))-1]) ms")
    }
}
