import AppKit
import Observation
import XCTest
@testable import FloatingAgenda

@MainActor
final class RefreshCoordinatorTests: XCTestCase {
    func testSharedClockAdvancesEvenWithoutDataAndObserversRegisterOnce() {
        var reasons: [RefreshCoordinator.Trigger] = []
        let coordinator = RefreshCoordinator(refresh: { reason, _ in reasons.append(reason) },
                                             setDemand: { _ in XCTFail("時間不能改變排程需求") })
        coordinator.start()
        coordinator.start()
        let changed = expectation(description: "時間更新")
        withObservationTracking { _ = coordinator.clock.now } onChange: { changed.fulfill() }
        let minute = Fixture.date(2026, 12, 23, 8, 30)
        coordinator.update(.minute, now: minute)
        wait(for: [changed], timeout: 1)
        XCTAssertEqual(coordinator.clock.tick, minute)
        NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        coordinator.update(.manual)
        XCTAssertEqual(reasons, [.minute, .calendarChange, .wake, .manual])
    }

    func testSchedulePageOverridesPanelAndRestoresMostRecentDemand() {
        var log: [ScheduleDemand] = []
        let coordinator = RefreshCoordinator(refresh: { _, _ in XCTFail() }, setDemand: { log.append($0) })
        let nav = SettingsNavigation()
        nav.onSchedulesVisible = coordinator.setScheduleSettingsVisible
        let visible = ScheduleDemand.visible(hidden: ["local.a"])
        nav.page = .schedules
        coordinator.setPanelDemand(visible)
        coordinator.setPanelDemand(visible)
        nav.isPresented = true
        coordinator.setPanelDemand(.none)
        nav.page = .appearance
        nav.page = .schedules
        coordinator.setPanelDemand(visible)
        nav.isPresented = false
        XCTAssertEqual(log, [visible, .all, .none, .all, visible])
    }

    func testRealPanelDemandTracksModesVisibilityAndSettings() throws {
        guard NSScreen.main != nil else { throw XCTSkip("需要圖形工作階段") }
        let settings = Fixture.settings()
        settings.hiddenScheduleLabels = ["local.a"]
        let panel = PanelController(settings: settings)
        var demand: ScheduleDemand = .none
        panel.onScheduleDemand = { demand = $0 }
        defer { panel.hide() }
        let visible = ScheduleDemand.visible(hidden: ["local.a"])
        panel.show()
        XCTAssertEqual(demand, visible)
        panel.setDisplayMode(.collapsed)
        XCTAssertEqual(demand, .none)
        panel.setDisplayMode(.character)
        XCTAssertEqual(demand, .none)
        panel.toggleCharacterExpanded()
        XCTAssertEqual(demand, visible)
        panel.hide()
        XCTAssertEqual(demand, .none)
        panel.show()
        XCTAssertEqual(demand, visible)
        settings.showSchedules = false
        panel.reloadPanelContent()
        XCTAssertEqual(demand, .none)
    }

    func testFramesMatchPixelDefinitionsAcrossBlinkCycle() throws {
        let skin = CharacterAnimation.builtinSkin
        for mood in Mood.allCases {
            for tick in [0, 1, 2, 12, 125] {
                let grid = try PixelSprite.Grid(CharacterAnimation.rows(mood: mood, tick: tick))
                let expected = try XCTUnwrap(PixelSprite.image(grid, palette: .init(body: mood.bodyColor)))
                let actual = try XCTUnwrap(CharacterAnimation.image(skin: skin, mood: mood, tick: tick))
                XCTAssertEqual(actual.dataProvider?.data as Data?, expected.dataProvider?.data as Data?)
                if !CharacterAnimation.isBlinking(tick: tick, mood: mood) {
                    XCTAssertTrue(actual === skin.image(mood: mood, index: tick))
                }
            }
        }
    }
}
