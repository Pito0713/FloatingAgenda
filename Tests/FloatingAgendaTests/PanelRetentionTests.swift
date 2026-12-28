import AppKit
import XCTest
@testable import FloatingAgenda

/// 切換顯示狀態時，卡片不能忘記使用者的操作，也不能閃過比螢幕還高的尺寸。
/// 走真正的 `PanelController`，使用者看不到這些視窗。
@MainActor
final class PanelRetentionTests: XCTestCase {
    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }

    private func fill(_ count: Int) {
        let now = Date()
        let items = (0..<count).map {
            Fixture.reminder("提醒 \($0)", due: now.addingTimeInterval(Double($0 + 1) * 60), dueHasTime: true)
        }
        AgendaStore.shared.setRemindersState(.loaded(items: items, total: count))
    }

    private func expandedCharacter() -> PanelController {
        let settings = Fixture.settings()
        settings.displayMode = .character
        let controller = PanelController(settings: settings)
        controller.toggleCharacterExpanded()
        settle()
        return controller
    }

    override func setUp() async throws {
        guard NSScreen.main != nil else { throw XCTSkip("需要圖形工作階段") }
    }

    override func tearDown() async throws {
        AgendaStore.shared.setRemindersState(.loading)
    }

    /// 2026-12-25 實測：收起的區塊在角色收回再展開後全部彈開。
    func testCollapsedSectionSurvivesCharacterRoundTrip() throws {
        fill(6)
        let controller = expandedCharacter()
        let open = controller.panelFrame.height
        // SwiftUI 只在已排上畫面的視窗處理點擊。全透明且不收真實滑鼠，使用者看不到也碰不到
        controller.panelWindow.alphaValue = 0
        controller.panelWindow.ignoresMouseEvents = true
        controller.panelWindow.orderFrontRegardless()
        defer { controller.panelWindow.orderOut(nil) }
        settle()

        // 「提醒事項」標題列的中心，行程區此時是一行「載入中…」
        let point = NSPoint(x: 160, y: open - 133)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            controller.panelWindow.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: controller.panelWindow.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)))
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        settle()
        let closed = controller.panelFrame.height
        XCTAssertLessThan(closed, open - 100, "前提：點標題要真的收起提醒區")

        controller.toggleCharacterExpanded()
        settle()
        controller.toggleCharacterExpanded()
        settle()
        XCTAssertEqual(controller.panelFrame.height, closed, accuracy: 1)
    }

    /// 內容超過螢幕時，舊版每次展開都先排出完整高度再縮回來，整份清單建兩次。
    func testReexpandingNeverOvershootsTheScreen() throws {
        fill(60)
        let controller = expandedCharacter()
        let limit = try XCTUnwrap(NSScreen.screens.map(\.visibleFrame.height).max())
        controller.toggleCharacterExpanded()
        settle()

        var heights: [CGFloat] = []
        let token = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: controller.panelWindow, queue: nil
        ) { _ in MainActor.assumeIsolated { heights.append(controller.panelFrame.height) } }
        defer { NotificationCenter.default.removeObserver(token) }
        controller.toggleCharacterExpanded()
        settle()
        XCTAssertFalse(heights.isEmpty, "前提：展開要真的改變尺寸")
        XCTAssertLessThanOrEqual(try XCTUnwrap(heights.max()), limit)
    }

    /// 保留的畫面藏起來時資料仍會變，回來要是新的。
    func testDataChangedWhileHiddenIsShownOnReturn() {
        fill(12)
        let settings = Fixture.settings()
        let controller = PanelController(settings: settings)
        settle()
        let before = controller.panelFrame.height
        controller.setDisplayMode(.collapsed)
        settle()
        fill(2)
        controller.setDisplayMode(.full)
        settle()
        let after = controller.panelFrame.height
        XCTAssertLessThan(after, before - 100)

        let fresh = PanelController(settings: settings)
        settle()
        XCTAssertEqual(after, fresh.panelFrame.height, accuracy: 1)
    }

    // MARK: - 泡泡計時器

    /// 藏起來的畫面不會再更新，計時器放在 View 裡就停不下來，所以由 controller 控制。
    func testBubbleTimerRunsOnlyWhileTheBubbleIsVisible() {
        let settings = Fixture.settings()
        settings.displayMode = .character
        let controller = PanelController(settings: settings)
        controller.panelWindow.alphaValue = 0
        controller.panelWindow.ignoresMouseEvents = true
        XCTAssertFalse(controller.isBubblePulseRunning, "還沒顯示")
        controller.show()
        defer { controller.hide() }
        XCTAssertTrue(controller.isBubblePulseRunning)

        controller.toggleCharacterExpanded()
        XCTAssertFalse(controller.isBubblePulseRunning, "展開成卡片")
        controller.toggleCharacterExpanded()
        XCTAssertTrue(controller.isBubblePulseRunning)

        settings.showBubble = false
        controller.reloadPanelContent()
        XCTAssertFalse(controller.isBubblePulseRunning, "關掉泡泡")
        settings.showBubble = true
        controller.reloadPanelContent()

        controller.setDisplayMode(.full)
        XCTAssertFalse(controller.isBubblePulseRunning, "換成完整模式")
        controller.setDisplayMode(.character)
        XCTAssertTrue(controller.isBubblePulseRunning)
        controller.hide()
        XCTAssertFalse(controller.isBubblePulseRunning, "隱藏面板")
    }

    // MARK: - 雙欄

    /// 雙欄較矮，貼著螢幕右緣時會被推向左，收合後要回到使用者原本放的位置。
    func testTwoColumnCardIsShorterAndReturnsToItsPlace() throws {
        fill(3)
        let mock = MockData.projects()
        let projects = ProjectStore(root: FileManager.default.temporaryDirectory) { _ in
            .loaded(items: mock, total: mock.count)
        }
        projects.refresh()
        // 專案在背景載入。機器忙的時候固定等 0.3 秒不夠，會量到還沒有專案的卡片
        let deadline = Date().addingTimeInterval(5)
        while projects.state == .loading, Date() < deadline { settle() }
        XCTAssertNotEqual(projects.state, .loading, "前提：專案已載入")
        let settings = Fixture.settings()
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let corner = CGPoint(x: screen.maxX - PanelMetrics.width - 20, y: screen.maxY - 20)
        settings.panelTopLeft = corner
        let controller = PanelController(settings: settings, projects: projects)
        settle()
        let single = controller.panelFrame
        XCTAssertEqual(single.width, PanelMetrics.width, accuracy: 1)

        settings.twoColumnCard = true
        controller.reloadPanelContent()
        settle()
        let double = controller.panelFrame
        XCTAssertEqual(double.width, PanelMetrics.twoColumnWidth, accuracy: 1)
        XCTAssertLessThan(double.height, single.height - 50)
        XCTAssertLessThanOrEqual(double.maxX, screen.maxX + 0.5)
        XCTAssertLessThan(double.minX, corner.x - 100, "前提：真的被推過")

        controller.setDisplayMode(.collapsed)
        settle()
        XCTAssertEqual(controller.panelFrame.minX, corner.x, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(settings.panelTopLeft).x, corner.x, accuracy: 1)
    }

    /// 右欄沒有內容就不要留一塊空白。
    func testTwoColumnsNeedSomethingInTheRightColumn() {
        fill(3)
        let settings = Fixture.settings()
        settings.twoColumnCard = true
        let controller = PanelController(settings: settings)
        settle()
        XCTAssertEqual(controller.panelFrame.width, PanelMetrics.width, accuracy: 1)
    }

    // MARK: - 快速啟動

    /// 在設定新增或移除後，開著的卡片要立刻跟上。收合模式只有兩列，不受影響。
    func testQuickLaunchChangesAppearOnTheOpenCard() {
        fill(3)
        let settings = Fixture.settings()
        let controller = PanelController(settings: settings)
        settle()
        let before = controller.panelFrame.height

        settings.quickLaunchItems = MockData.quickLaunchItems()
        settle()
        XCTAssertGreaterThan(controller.panelFrame.height, before + 50)

        settings.quickLaunchItems = []
        settle()
        XCTAssertEqual(controller.panelFrame.height, before, accuracy: 1)

        controller.setDisplayMode(.collapsed)
        settle()
        let collapsed = controller.panelFrame.height
        settings.quickLaunchItems = MockData.quickLaunchItems()
        settle()
        XCTAssertEqual(controller.panelFrame.height, collapsed, accuracy: 1)
    }

    /// 只有快速啟動也算右欄有內容
    func testQuickLaunchAloneFillsTheRightColumn() {
        fill(3)
        let settings = Fixture.settings()
        settings.twoColumnCard = true
        settings.quickLaunchItems = MockData.quickLaunchItems()
        let controller = PanelController(settings: settings)
        settle()
        XCTAssertEqual(controller.panelFrame.width, PanelMetrics.twoColumnWidth, accuracy: 1)
    }

    // MARK: - 角色大小

    /// 角色的右下角釘在原地，放大往左上長。
    func testCharacterScaleGrowsFromTheBottomRight() {
        let settings = Fixture.settings()
        settings.displayMode = .character
        settings.showBubble = false
        let controller = PanelController(settings: settings)
        settle()
        let before = controller.panelFrame
        settings.characterScale = 2
        controller.reloadPanelContent()
        settle()
        let after = controller.panelFrame
        XCTAssertEqual(before.width, 80, accuracy: 1)
        XCTAssertEqual(after.width, 144, accuracy: 1)
        XCTAssertEqual(after.height, 144, accuracy: 1)
        XCTAssertEqual(after.maxX, before.maxX, accuracy: 1)
        XCTAssertEqual(after.minY, before.minY, accuracy: 1)
    }
}
