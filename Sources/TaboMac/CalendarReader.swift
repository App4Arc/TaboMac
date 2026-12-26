import AppKit
import EventKit
import TaboCore

struct DayEvent: Identifiable, Equatable, Sendable {
    let id: Int
    var title: String
    var time: EventList.Time
    var color: CGColor?
}

/// Reads the events of one day, while the panel shows them. Never writes, and
/// keeps nothing.
@MainActor
final class CalendarReader {
    enum Access { case allowed, notAsked, denied }

    static var access: Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    /// Only ever called for a click on Allow.
    static func ask(_ done: @escaping @MainActor () -> Void) {
        let store = EKEventStore()
        store.requestFullAccessToEvents { _, _ in
            withExtendedLifetime(store) {}
            DispatchQueue.main.async { done() }
        }
    }

    private var store: EKEventStore?
    private var token: NSObjectProtocol?
    private var asked = 0

    /// `onChange` is called when an event changes while the panel is open.
    func open(onChange: @escaping @MainActor () -> Void) {
        guard store == nil, Self.access == .allowed else { return }
        let store = EKEventStore()
        self.store = store
        token = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { onChange() }
        }
    }

    func close() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        store = nil
        asked += 1
    }

    func read(_ day: DateInterval, _ done: @escaping @MainActor ([DayEvent]) -> Void) {
        guard let store else { return }
        asked += 1
        let number = asked
        nonisolated(unsafe) let source = store
        DispatchQueue.global(qos: .userInitiated).async {
            let found = source.events(matching: source.predicateForEvents(withStart: day.start, end: day.end, calendars: nil))
                // An event that ends at midnight does not belong to the next day.
                .filter { $0.startDate < day.end && ($0.endDate > day.start || $0.startDate == day.start) }
                .sorted { ($0.isAllDay ? 0 : 1, $0.startDate, $0.title ?? "") < ($1.isAllDay ? 0 : 1, $1.startDate, $1.title ?? "") }
            let events = found.enumerated().map { index, event in
                DayEvent(id: index, title: Limits.text(event.title ?? "Event"),
                         time: EventList.time(start: event.startDate, end: event.endDate, isAllDay: event.isAllDay, on: day),
                         color: event.calendar?.cgColor)
            }
            DispatchQueue.main.async { [weak self] in
                if let self, number == asked { done(events) }
            }
        }
    }
}
