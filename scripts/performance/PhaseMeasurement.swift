// 兩個版本共用的隔離量測，執行方式見 docs/verification/performance-20261223.md。
import SwiftUI
import XCTest

@testable import FloatingAgenda

@MainActor
final class PhaseMeasurement: XCTestCase {
    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func document(_ name: String) -> Data {
        Data(("# \(name)\n> 狀態：🟢\n## 進行中\n- [ ] check\n## 備註\n" + String(repeating: "a", count: 2900)).utf8)
    }

    private func waitFor(_ check: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(75)
        while !check() {
            guard ContinuousClock.now < deadline else { throw CocoaError(.fileReadUnknown) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private struct Card: View {
        let store: ProjectStore
        var body: some View {
            WidgetView(
                eventsState: .loaded(items: [], total: 0),
                remindersState: .loaded(items: [], total: 0),
                background: .opaque, now: Fixture.date(2026, 12, 23),
                projectsState: store.state
            )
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

    func testMatchedUpdates() async throws {
        guard NSScreen.main != nil else { throw XCTSkip() }
        let root = try makeRoot()
        let reviews = try makeRoot()
        for id in 0..<10 {
            let folder = root.appendingPathComponent("p\(id)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try document("P\(id)-0000000000").write(to: folder.appendingPathComponent("latest.md"))
        }
        let store = ProjectStore(root: root, reviewRoot: reviews)
        let start = ContinuousClock.now
        store.start()
        try await waitFor { store.allProjects.count == 10 }
        let view = NSHostingView(rootView: Card(store: store))
        let window = FloatingPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize))
        window.contentView = view
        defer { window.contentView = nil }
        _ = try pixels(view)
        try await Task.sleep(for: .milliseconds(150))
        var initial = try pixels(view)
        let previous = ProcessInfo.processInfo.environment["PREVIOUS"] == "1"
        var begins = [UInt64]()
        var ends = [UInt64]()
        var titles = (0..<10).map { "P\($0)-0000000000" }
        var seed: UInt64 = 20_261_223
        for i in 0..<100 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            let phase = 200 + i * 595 + Int((seed >> 32) % 260)
            try await Task.sleep(until: start + .milliseconds(phase), clock: .continuous)
            let id = i % 10
            titles[id] =
                "P\(id)-" + String(repeating: "1", count: 1 + i / 10)
                + String(repeating: "0", count: 9 - i / 10)
            let data = document(titles[id])
            let file = root.appendingPathComponent("p\(id)/latest.md")
            begins.append(DispatchTime.now().uptimeNanoseconds)
            try data.write(to: file, options: i.isMultiple(of: 2) ? .atomic : [])
            if previous && i < 99 { continue }
            try await waitFor { store.allProjects.map(\.name).sorted() == titles }
            let image = try pixels(view)
            ends.append(DispatchTime.now().uptimeNanoseconds)
            XCTAssertNotEqual(image, initial)
            initial = image
        }
        XCTAssertEqual(ends.count, previous ? 1 : 100)
        let times = begins.enumerated().map { Double(ends[previous ? 0 : $0.offset] - $0.element) / 1e6 }
        print("Phase card ms", times)
        let sorted = times.sorted()
        print("Phase stats", sorted.first!, (sorted[49] + sorted[50]) / 2, sorted[94], sorted.last!)
        print("Phase start ms", begins.map { Double($0 - begins[0]) / 1e6 })
    }
}
