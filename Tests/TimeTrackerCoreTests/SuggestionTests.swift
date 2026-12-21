import Foundation
import TimeTrackerCore
import XCTest

final class SuggestionTests: XCTestCase {
    private let project = UUID()
    private let other = UUID()

    func testOnlySuggestsCompletedEntriesOfTheSameProject() {
        let entries = [
            entry("Design review", project: project, minutesAgo: 30),
            entry("Design sync", project: other, minutesAgo: 20),
            entry("Design notes", project: nil, minutesAgo: 10),
            entry("Design running", project: project, minutesAgo: 5, running: true)
        ]

        XCTAssertEqual(names("des", project: project, in: entries), ["Design review"])
        XCTAssertEqual(names("des", project: nil, in: entries), ["Design notes"])
    }

    func testRanksPrefixThenWordThenSubstringMatchesAndMostRecentFirst() {
        let entries = [
            entry("Call with Ana", project: project, minutesAgo: 1),
            entry("Weekly planning", project: project, minutesAgo: 50),
            entry("Planning sprint", project: project, minutesAgo: 40),
            entry("Plan roadmap", project: project, minutesAgo: 10),
            entry("Explanation draft", project: project, minutesAgo: 5)
        ]

        XCTAssertEqual(names("plan", project: project, in: entries),
                       ["Plan roadmap", "Planning sprint", "Weekly planning", "Explanation draft"])
    }

    func testMatchesIgnoringCaseAccentsAndSpacingAndListsEachNameOnce() {
        let entries = [
            entry("Café  meeting", project: project, minutesAgo: 30),
            entry("cafe meeting", project: project, minutesAgo: 10),
            entry("Coffee", project: project, minutesAgo: 5)
        ]

        XCTAssertEqual(names("CAFÉ ", project: project, in: entries), ["cafe meeting"])
    }

    func testSkipsExactMatchesEmptyQueriesAndRespectsLimit() {
        let entries = (1...8).map { entry("Task \($0)", project: project, minutesAgo: $0) }
            + [entry("Task", project: project, minutesAgo: 0)]

        XCTAssertEqual(names("   ", project: project, in: entries), [])
        XCTAssertEqual(names("task", project: project, in: entries).count, 6)
        XCTAssertFalse(names("task", project: project, in: entries).contains("Task"))
    }

    private func names(_ query: String, project: UUID?, in entries: [TimeEntry]) -> [String] {
        TimeEntry.suggestions(matching: query, projectID: project, in: entries).map(\.description)
    }

    private func entry(_ name: String, project: UUID?, minutesAgo: Int, running: Bool = false) -> TimeEntry {
        let start = Date(timeIntervalSinceReferenceDate: 1_000_000 - Double(minutesAgo) * 60)
        var entry = TimeEntry(description: name, projectID: project, billable: false, start: start)
        if !running { entry.timeInterval.end = start.addingTimeInterval(60) }
        return entry
    }
}
