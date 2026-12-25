import AppKit
import Observation

/// 全 App 只排一次分鐘校正。資料來源自己的變更通知仍直接交給各 Store。
@MainActor
final class RefreshCoordinator {
    enum Trigger {
        case minute, wake, calendarChange, manual
    }

    static let shared = RefreshCoordinator(
        refresh: { trigger, now in
            AgendaStore.shared.refresh(now: now)
            switch trigger {
            case .minute:
                ProjectStore.shared.reconcile()
                ScheduleStore.shared.refresh()
            case .manual:
                ProjectStore.shared.refresh()
                ScheduleStore.shared.refreshAll()
            case .wake, .calendarChange:
                ProjectStore.shared.refresh()
                ScheduleStore.shared.refresh()
            }
        },
        setDemand: { ScheduleStore.shared.setDemand($0) }
    )

    let clock = DisplayClock()
    private let refresh: (Trigger, Date) -> Void
    private let setDemand: (ScheduleDemand) -> Void
    private var panelDemand: ScheduleDemand = .none
    private var settingsVisible = false
    private var currentDemand: ScheduleDemand = .none
    private nonisolated(unsafe) var timer: Timer?
    private nonisolated(unsafe) var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(refresh: @escaping (Trigger, Date) -> Void, setDemand: @escaping (ScheduleDemand) -> Void) {
        self.refresh = refresh
        self.setDemand = setDemand
    }

    deinit {
        timer?.invalidate()
        for (center, token) in observers { center.removeObserver(token) }
    }

    func start() {
        guard timer == nil else { return }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification, .wake)
        observe(.default, .NSCalendarDayChanged, .calendarChange)
        observe(.default, .NSSystemTimeZoneDidChange, .calendarChange)
        observe(.default, .NSSystemClockDidChange, .calendarChange)
        let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update(.minute) }
        }
        timer.tolerance = 5
        self.timer = timer
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ trigger: Trigger) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update(trigger) }
        }
        observers.append((center, token))
    }

    func update(_ trigger: Trigger, now: Date = Date()) {
        clock.tick = now
        refresh(trigger, now)
    }

    func setPanelDemand(_ demand: ScheduleDemand) {
        panelDemand = demand
        updateDemand()
    }

    func setScheduleSettingsVisible(_ visible: Bool) {
        settingsVisible = visible
        updateDemand()
    }

    private func updateDemand() {
        let demand = settingsVisible ? .all : panelDemand
        guard currentDemand != demand else { return }
        currentDemand = demand
        setDemand(demand)
    }
}

/// 資料相同也要更新逾期和相對時間。中途開窗或收到資料時以當下時間顯示。
@MainActor @Observable
final class DisplayClock {
    fileprivate(set) var tick = Date()

    var now: Date {
        _ = tick
        return Date()
    }
}
