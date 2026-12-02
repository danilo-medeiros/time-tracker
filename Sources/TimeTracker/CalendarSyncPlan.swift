import Foundation
import TimeTrackerCore

struct CalendarSession {
    let id: UUID
    let title: String
    let start: Date
    let end: Date
    let notes: String
    var isAllDay = false

    static func completed(in data: TrackingData) -> [CalendarSession] {
        let projectNames = Dictionary(data.projects.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let duration = DateComponentsFormatter()
        duration.allowedUnits = [.day, .hour, .minute, .second]
        duration.unitsStyle = .abbreviated
        duration.maximumUnitCount = 2
        return data.entries.compactMap { entry in
            let start = entry.timeInterval.start
            guard let end = entry.timeInterval.end, end > start else { return nil }
            let elapsed = duration.string(from: end.timeIntervalSince(start)) ?? "0s"
            let project = entry.projectID.flatMap { projectNames[$0] }
            let notes = project.map { "Project: \($0)\nDuration: \(elapsed)" } ?? "Duration: \(elapsed)"
            return CalendarSession(id: entry.id, title: entry.title, start: start, end: end, notes: notes)
        }
    }

    func matches(_ other: CalendarSession) -> Bool {
        // Calendar accounts may round fractional seconds when saving events.
        title == other.title && abs(start.timeIntervalSince(other.start)) < 1 &&
            abs(end.timeIntervalSince(other.end)) < 1 && notes == other.notes && isAllDay == other.isAllDay
    }
}

struct CalendarSyncPlan {
    struct Existing {
        let identifier: String
        let session: CalendarSession
    }

    struct Upsert {
        let identifier: String?
        let session: CalendarSession
    }

    private(set) var upserts: [Upsert] = []
    private(set) var removals: [String] = []
    private(set) var unchanged: [UUID: String] = [:]

    init(sessions: [CalendarSession], existing: [Existing]) {
        var bySession = Dictionary(grouping: existing, by: \.session.id)
        for session in sessions {
            let matches = bySession.removeValue(forKey: session.id) ?? []
            if let match = matches.first, session.matches(match.session) {
                unchanged[session.id] = match.identifier
            } else {
                upserts.append(Upsert(identifier: matches.first?.identifier, session: session))
            }
            removals.append(contentsOf: matches.dropFirst().map(\.identifier))
        }
        removals.append(contentsOf: bySession.values.flatMap { $0.map(\.identifier) })
    }
}
