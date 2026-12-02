import Foundation
import TimeTrackerCore
import XCTest
@testable import TimeTracker

final class ReportChartTests: XCTestCase {
    func testHoverSelectsTheProjectAtThePointerWithNoVerticalGaps() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let day = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        var first = TimeEntry(description: "Planning", projectID: UUID(), billable: false, start: day)
        first.timeInterval.end = day.addingTimeInterval(3600)
        var second = TimeEntry(description: "Review", projectID: nil, billable: false,
                               start: day.addingTimeInterval(3600))
        second.timeInterval.end = day.addingTimeInterval(10800)
        let report = TimeReport(entries: [first, second], period: .week, containing: day, calendar: calendar)
        let reportDay = try XCTUnwrap(report.days.first { $0.date == day })
        let segments = BarSegment.stack(reportDay)
        let bars = [segments, []]

        XCTAssertEqual(segments.map(\.hours), [0..<1, 1..<3])
        XCTAssertEqual(BarSegment.hitTest(day: 0.1, hours: 0.5, bars: bars)?.projectID, first.projectID)
        let boundary = try XCTUnwrap(BarSegment.hitTest(day: 0.1, hours: 1, bars: bars))
        XCTAssertEqual(boundary.projectName(in: [:]), "No project")
        XCTAssertEqual(boundary.entries.map(\.title), ["Review"])
        XCTAssertNil(BarSegment.hitTest(day: 0.4, hours: 0.5, bars: bars))
        XCTAssertNil(BarSegment.hitTest(day: 0, hours: 3.1, bars: bars))
        XCTAssertNil(BarSegment.hitTest(day: 1, hours: 0.5, bars: bars))
    }

    func testStackGroupsByProjectAndSortsTooltipEntriesByDailyDuration() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let day = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        let nextDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: day))
        let projectID = UUID()
        var first = TimeEntry(description: "Résumé review", projectID: projectID, billable: false, start: day)
        first.timeInterval.end = day.addingTimeInterval(3600)
        var planning = TimeEntry(description: "Planning", projectID: projectID, billable: false,
                                 start: day.addingTimeInterval(7200))
        planning.timeInterval.end = day.addingTimeInterval(18000)
        var otherProject = TimeEntry(description: first.description, projectID: UUID(), billable: false,
                                     start: day.addingTimeInterval(3600))
        otherProject.timeInterval.end = day.addingTimeInterval(7200)
        var overnight = TimeEntry(description: " RESUME  REVIEW ", projectID: projectID, billable: true,
                                  start: nextDay.addingTimeInterval(-3600))
        overnight.timeInterval.end = nextDay.addingTimeInterval(3600)

        let report = TimeReport(entries: [first, otherProject, planning, overnight], period: .month,
                                containing: day, calendar: calendar)
        let firstDay = try XCTUnwrap(report.days.first { $0.date == day })
        let secondDay = try XCTUnwrap(report.days.first { $0.date == nextDay })
        let firstStack = BarSegment.stack(firstDay)
        let secondStack = BarSegment.stack(secondDay)

        XCTAssertEqual(firstStack.map(\.projectID), [projectID, otherProject.projectID])
        XCTAssertEqual(firstStack.map(\.duration), [18000, 3600])
        XCTAssertEqual(firstStack.map(\.durationText), ["5h", "1h"])
        let projectSegment = try XCTUnwrap(firstStack.first)
        XCTAssertEqual(projectSegment.projectName(in: [projectID: "Website"]), "Website")
        XCTAssertEqual(projectSegment.entries.map(\.title), ["Planning", "Résumé review"])
        XCTAssertEqual(projectSegment.entries.map(\.durationText), ["3h", "2h"])
        XCTAssertEqual(firstStack.last?.hours.upperBound, firstDay.hours)
        XCTAssertEqual(secondStack.map(\.projectID), [projectID])
        XCTAssertEqual(secondStack.flatMap(\.entries).map(\.id), [overnight.id])
        XCTAssertEqual(secondStack.map(\.duration), [3600])
    }
}
