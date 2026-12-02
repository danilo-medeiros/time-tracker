import Foundation
import TimeTrackerCore
import XCTest
@testable import TimeTracker

final class CalendarSyncTests: XCTestCase {
    func testCalendarSessionsRepresentIndividualCompletedEntries() throws {
        let project = Project(name: "Website", billable: false)
        let start = Date(timeIntervalSinceReferenceDate: 750_000_000)
        var first = TimeEntry(description: "Design", projectID: project.id, billable: false, start: start)
        first.timeInterval.end = start.addingTimeInterval(3600)
        var second = TimeEntry(description: "Design", projectID: project.id, billable: false,
                               start: start.addingTimeInterval(7200))
        second.timeInterval.end = start.addingTimeInterval(9000)
        let running = TimeEntry(description: "Still running", projectID: project.id, billable: false, start: start)
        var data = TrackingData()
        data.projects = [project]
        data.entries = [first, second, running]

        let sessions = CalendarSession.completed(in: data)
        XCTAssertEqual(sessions.map(\.id), [first.id, second.id])
        XCTAssertEqual(sessions.map(\.title), ["Design", "Design"])
        XCTAssertEqual(sessions.map(\.start), [start, second.timeInterval.start])
        XCTAssertEqual(sessions.map(\.end), [first.timeInterval.end, second.timeInterval.end].compactMap { $0 })
        XCTAssertTrue(sessions.allSatisfy { $0.notes.contains("Website") })
    }

    func testSyncPlanCreatesUpdatesAndDeletesWithoutDuplicatingEvents() {
        let start = Date(timeIntervalSinceReferenceDate: 750_000_000)
        let end = start.addingTimeInterval(3600)
        let unchanged = CalendarSession(id: UUID(), title: "Design", start: start, end: end, notes: "")
        let edited = CalendarSession(id: UUID(), title: "Review", start: start, end: end, notes: "")
        let beforeEdit = CalendarSession(id: edited.id, title: "Draft", start: start, end: end, notes: "")
        let deleted = CalendarSession(id: UUID(), title: "Deleted", start: start, end: end, notes: "")
        let new = CalendarSession(id: UUID(), title: "New entry", start: start, end: end, notes: "")
        let current: [CalendarSyncPlan.Existing] = [
            .init(identifier: "unchanged", session: unchanged),
            .init(identifier: "duplicate", session: unchanged),
            .init(identifier: "edited", session: beforeEdit),
            .init(identifier: "deleted", session: deleted)
        ]

        let plan = CalendarSyncPlan(sessions: [unchanged, edited, new], existing: current)

        XCTAssertEqual(plan.upserts.map(\.identifier), ["edited", nil])
        XCTAssertEqual(plan.upserts.map(\.session.id), [edited.id, new.id])
        XCTAssertEqual(plan.upserts.first?.session.title, "Review")
        XCTAssertEqual(Set(plan.removals), ["duplicate", "deleted"])
        XCTAssertEqual(plan.unchanged, [unchanged.id: "unchanged"])

        let afterSync: [CalendarSyncPlan.Existing] = [
            .init(identifier: "unchanged", session: unchanged),
            .init(identifier: "edited", session: edited),
            .init(identifier: "created", session: new)
        ]
        let retry = CalendarSyncPlan(sessions: [unchanged, edited, new], existing: afterSync)
        XCTAssertTrue(retry.upserts.isEmpty)
        XCTAssertTrue(retry.removals.isEmpty)
    }

    func testCheckpointRecoversOwnershipAndSearchBoundsForDeletedEntries() throws {
        let start = Date(timeIntervalSinceReferenceDate: 750_000_000)
        let session = CalendarSession(id: UUID(), title: "Design", start: start,
                                      end: start.addingTimeInterval(3600), notes: "")
        var checkpoint = CalendarSyncCheckpoint()
        checkpoint.include([session])
        checkpoint.identifiersByCalendar["selected"] = [session.id: "event"]
        let marker = checkpoint.url(for: session.id)
        let bytes = try JSONEncoder().encode(checkpoint)
        var restored = try JSONDecoder().decode(CalendarSyncCheckpoint.self, from: bytes)
        restored.include([])

        XCTAssertEqual(restored.sessionID(for: marker), session.id)
        XCTAssertNil(CalendarSyncCheckpoint().sessionID(for: marker))
        XCTAssertNil(restored.sessionID(for: URL(string: "https://example.com")))
        XCTAssertEqual(restored.firstStart, start)
        XCTAssertEqual(restored.lastEnd, session.end)
        XCTAssertEqual(restored.identifiersByCalendar["selected"], [session.id: "event"])
    }
}
