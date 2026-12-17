import AppKit
import Observation
import SwiftUI
import XCTest
@testable import FloatingAgenda

@MainActor
final class SettingsWindowTests: XCTestCase {
    func testCompactMenuDoesNotGrowWithShortcutCount() {
        let item = QuickLaunchItem(name: "範例", command: ["/bin/echo"])
        @MainActor func height(_ count: Int) -> CGFloat {
            let view = MenuBarView(delegate: nil, snapshotQuickLaunchItems: Array(repeating: item, count: count))
            let host = NSHostingView(rootView: view.fixedSize())
            return host.fittingSize.height
        }
        XCTAssertLessThan(height(0), 180)
        XCTAssertEqual(height(1), height(100), accuracy: 1)
    }

    func testSearchUsesFolderAndTitleWithoutChangingVisibility() {
        let items = MockData.projects()
        XCTAssertEqual(ProjectVisibilityList.matches(items, query: "  a ").map(\.id), ["專案 A"])
        XCTAssertEqual(ProjectVisibilityList.matches(items.reversed(), query: " ").map(\.id), items.map(\.id))
        XCTAssertTrue(ProjectVisibilityList.matches(items, query: "不存在").isEmpty)
        let item = ProjectItem(id: "example-repo", name: "開發工具", status: .green, statusText: "",
                               updated: nil, done: 0, total: 0, openTodos: [], blocker: nil,
                               fileURL: URL(fileURLWithPath: "/tmp/mock/latest.md"))
        XCTAssertEqual(ProjectVisibilityList.matches([item], query: "工具"), [item])
        XCTAssertEqual(ProjectVisibilityList.matches([item], query: "REPO"), [item])
    }

    func testQuickLaunchUpdatesNotifyTheMenu() {
        let settings = Fixture.settings()
        let changed = expectation(description: "選單收到快速啟動更新")
        withObservationTracking {
            _ = settings.quickLaunchItems
        } onChange: {
            changed.fulfill()
        }
        settings.quickLaunchItems.append(QuickLaunchItem(name: "範例", command: ["/bin/echo"]))
        wait(for: [changed], timeout: 1)
    }

    func testSettingsNavigationDoesNotChangeFloatingPanel() {
        let panel = PanelController(settings: Fixture.settings())
        let window = SettingsWindow(panel: panel)
        defer { window.close() }
        XCTAssertFalse(window.isReleasedWhenClosed)
        XCTAssertTrue(window.canBecomeKey)
        let originalFrame = panel.panelFrame
        let size = window.frame.size
        for page in SettingsPage.allCases {
            window.navigation.page = page
            window.contentView?.layoutSubtreeIfNeeded()
            XCTAssertEqual(window.frame.size, size)
            XCTAssertEqual(panel.panelFrame, originalFrame)
            XCTAssertFalse(panel.isVisible)
        }
        window.close()
        XCTAssertEqual(window.navigation.page, .launch)
    }
}
