import Foundation

/// The day whose events are shown.
public struct DayPager: Equatable {
    /// Days from today, so "today" stays right after midnight.
    public private(set) var offset = 0
    public init() {}

    public var isToday: Bool { offset == 0 }
    public mutating func previous() { offset -= 1 }
    public mutating func next() { offset += 1 }
    public mutating func today() { offset = 0 }

    /// From midnight to midnight. Days are not always 24 hours long.
    public func interval(now: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: offset, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        return DateInterval(start: calendar.startOfDay(for: start), end: calendar.startOfDay(for: end))
    }

    /// "Today" and its neighbours by name, other days by date.
    public func title(now: Date, calendar: Calendar, locale: Locale = .current) -> String {
        switch offset {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default:
            var style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.abbreviated).day().month(.abbreviated)
            let start = interval(now: now, calendar: calendar).start
            if !calendar.isDate(start, equalTo: now, toGranularity: .year) { style = style.year() }
            return start.formatted(style)
        }
    }
}

public enum EventList {
    /// Rows the panel has for events. The last one says how many are left out.
    public static let rows = 6

    public static func shown(of count: Int) -> (events: Int, more: Int) {
        count <= rows ? (count, 0) : (rows - 1, count - rows + 1)
    }

    /// What to show for an event's time on the day that is shown.
    public enum Time: Equatable { case allDay, from(Date), until(Date) }

    public static func time(start: Date, end: Date, isAllDay: Bool, on day: DateInterval) -> Time {
        if isAllDay || (start <= day.start && end >= day.end) { return .allDay }
        return start < day.start ? .until(end) : .from(start)
    }
}
