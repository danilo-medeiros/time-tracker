import EventKit
import Foundation
import TimeTrackerCore

struct CalendarDestination: Identifiable, Equatable {
    let id: String
    let name: String
    let account: String

    var label: String { "\(name) (\(account))" }
}

enum CalendarSyncError: LocalizedError {
    case accessRequired
    case destinationUnavailable

    var errorDescription: String? {
        switch self {
        case .accessRequired:
            return "Allow full Calendar access for Time Tracker in System Settings › Privacy & Security › Calendars."
        case .destinationUnavailable:
            return "The selected calendar is unavailable or read-only. Turn off sync and choose a writable calendar."
        }
    }
}

actor CalendarEventStore {
    private lazy var store = EKEventStore()
    private let localStore: LocalStore

    init(localStore: LocalStore) {
        self.localStore = localStore
    }

    private var hasAccess: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14, *) { return status == .fullAccess }
        return status == .authorized
    }

    func calendars(requestAccess: Bool = false) async throws -> [CalendarDestination]? {
        if requestAccess, !hasAccess {
            if #available(macOS 14, *) {
                _ = try await store.requestFullAccessToEvents()
            } else {
                _ = try await store.requestAccess(to: .event)
            }
        }
        guard hasAccess else {
            if requestAccess { throw CalendarSyncError.accessRequired }
            return nil
        }
        return store.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .map { CalendarDestination(id: $0.calendarIdentifier, name: $0.title, account: $0.source.title) }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    func sync(to destination: CalendarDestination) throws {
        guard hasAccess else { throw CalendarSyncError.accessRequired }
        guard let calendar = store.calendar(withIdentifier: destination.id), calendar.allowsContentModifications
        else { throw CalendarSyncError.destinationUnavailable }

        let file = localStore.directoryURL.appendingPathComponent("calendar-sync.json")
        try LocalStore.withExclusiveLock(for: file) {
            // A missing file may have been moved or restored. Treat only a saved, empty store as a deletion.
            guard let data = try localStore.loadIfPresent() else { return }
            let sessions = CalendarSession.completed(in: data)
            var checkpoint = try CalendarSyncCheckpoint.load(from: file)
            checkpoint.include(sessions)
            // Save the owner and search bounds before writing events so a retry can recover a committed batch.
            try checkpoint.save(to: file)

            let events = existingEvents(in: calendar, checkpoint: checkpoint)
            let snapshots = events.keys.sorted().compactMap { identifier -> CalendarSyncPlan.Existing? in
                guard let event = events[identifier], let id = checkpoint.sessionID(for: event.url),
                      let start = event.startDate, let end = event.endDate else { return nil }
                return CalendarSyncPlan.Existing(identifier: identifier, session: CalendarSession(
                    id: id, title: event.title ?? "", start: start, end: end,
                    notes: event.notes ?? "", isAllDay: event.isAllDay
                ))
            }
            let plan = CalendarSyncPlan(sessions: sessions, existing: snapshots)
            var saved = [UUID: EKEvent]()
            do {
                for change in plan.upserts {
                    let event = change.identifier.flatMap { events[$0] } ?? EKEvent(eventStore: store)
                    if change.identifier == nil {
                        event.calendar = calendar
                        if calendar.supportedEventAvailabilities.contains(.free) { event.availability = .free }
                    }
                    let session = change.session
                    event.title = session.title
                    event.isAllDay = false
                    event.startDate = session.start
                    event.endDate = session.end
                    event.notes = session.notes
                    event.url = checkpoint.url(for: session.id)
                    try store.save(event, span: .thisEvent, commit: false)
                    saved[session.id] = event
                }
                for identifier in plan.removals {
                    if let event = events[identifier] {
                        try store.remove(event, span: .thisEvent, commit: false)
                    }
                }
                if !plan.upserts.isEmpty || !plan.removals.isEmpty { try store.commit() }
            } catch {
                store.reset()
                throw error
            }

            var identifiers = plan.unchanged
            for (id, event) in saved {
                identifiers[id] = event.eventIdentifier
            }
            checkpoint.identifiersByCalendar[destination.id] = identifiers
            try checkpoint.save(to: file)
        }
    }

    private func existingEvents(in calendar: EKCalendar, checkpoint: CalendarSyncCheckpoint) -> [String: EKEvent] {
        var matches: [String: EKEvent] = [:]
        func collect(_ event: EKEvent) {
            guard event.calendar?.calendarIdentifier == calendar.calendarIdentifier,
                  let identifier = event.eventIdentifier, checkpoint.sessionID(for: event.url) != nil,
                  !event.hasRecurrenceRules, !event.isDetached
            else { return }
            matches[identifier] = event
        }

        if let identifiers = checkpoint.identifiersByCalendar[calendar.calendarIdentifier] {
            for identifier in identifiers.values {
                if let event = store.event(withIdentifier: identifier) { collect(event) }
            }
        }
        if let start = checkpoint.firstStart, let end = checkpoint.lastEnd {
            var from = start.addingTimeInterval(-1)
            let until = end.addingTimeInterval(1)
            while from < until {
                let to = min(until, from.addingTimeInterval(365 * 24 * 3600))
                let predicate = store.predicateForEvents(withStart: from, end: to, calendars: [calendar])
                store.events(matching: predicate).forEach(collect)
                from = to
            }
        }
        return matches
    }
}

struct CalendarSyncCheckpoint: Codable {
    private(set) var owner = UUID()
    var firstStart: Date?
    var lastEnd: Date?
    var identifiersByCalendar: [String: [UUID: String]] = [:]

    mutating func include(_ sessions: [CalendarSession]) {
        if let start = sessions.map(\.start).min() { firstStart = min(firstStart ?? start, start) }
        if let end = sessions.map(\.end).max() { lastEnd = max(lastEnd ?? end, end) }
    }

    func url(for id: UUID) -> URL {
        URL(string: "timetracker://calendar-sync/\(owner.uuidString)/\(id.uuidString)")!
    }

    func sessionID(for url: URL?) -> UUID? {
        guard let url, url.scheme == "timetracker", url.host == "calendar-sync",
              url.pathComponents.count == 3, url.pathComponents[1] == owner.uuidString
        else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }

    static func load(from file: URL) throws -> Self {
        do {
            return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Self()
        }
    }

    func save(to file: URL) throws {
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
