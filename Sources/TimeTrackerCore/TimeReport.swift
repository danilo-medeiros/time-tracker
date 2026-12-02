import Foundation

public struct TimeReport {
    public enum Period: Hashable {
        case week
        case month

        public var calendarComponent: Calendar.Component {
            switch self {
            case .week: return .weekOfYear
            case .month: return .month
            }
        }
    }

    public struct Day: Identifiable {
        public let date: Date
        public let sessions: [Session]

        public var id: Date { date }
        public var duration: TimeInterval { sessions.reduce(0) { $0 + $1.duration } }
        public var hours: Double { duration / 3600 }
    }

    public struct Session: Identifiable {
        public let entry: TimeEntry
        public let duration: TimeInterval

        public var id: UUID { entry.id }
    }

    public let days: [Day]
    public var totalDuration: TimeInterval { days.reduce(0) { $0 + $1.duration } }

    public init(entries: [TimeEntry], period: Period, containing date: Date, calendar: Calendar = .current) {
        guard let range = calendar.dateInterval(of: period.calendarComponent, for: date) else {
            days = []
            return
        }

        let sessions = entries.compactMap { entry -> (entry: TimeEntry, end: Date)? in
            let start = entry.timeInterval.start
            guard let end = entry.timeInterval.end, end > start,
                  start < range.end, end > range.start else { return nil }
            return (entry, end)
        }.sorted {
            $0.entry.timeInterval.start < $1.entry.timeInterval.start
        }

        var buckets: [Day] = []
        var cursor = range.start
        while cursor < range.end, let day = calendar.dateInterval(of: .day, for: cursor) {
            let dailySessions = sessions.compactMap { session -> Session? in
                let start = max(day.start, session.entry.timeInterval.start)
                let end = min(day.end, session.end)
                guard end > start else { return nil }
                return Session(entry: session.entry, duration: end.timeIntervalSince(start))
            }
            buckets.append(Day(date: day.start, sessions: dailySessions))
            cursor = day.end
        }
        days = buckets
    }
}
