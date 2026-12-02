import Foundation
import TimeTrackerCore
import XCTest

final class TimeReportTests: XCTestCase {
    func testWeekUsesCalendarBoundariesAndIncludesDaysWithNoHours() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        calendar.firstWeekday = 2
        let saturday = try date(in: calendar, month: 3, day: 8, hour: 23)
        let monday = try date(in: calendar, month: 3, day: 10, hour: 1)
        var session = TimeEntry(description: "Overnight", projectID: nil, billable: false, start: saturday)
        session.timeInterval.end = monday
        let week = TimeReport(entries: [session], period: .week, containing: saturday, calendar: calendar)

        XCTAssertEqual(week.days.count, 7)
        XCTAssertEqual(calendar.component(.weekday, from: try XCTUnwrap(week.days.first).date), 2)
        XCTAssertEqual(week.days.map(\.hours), [0, 0, 0, 0, 0, 1, 23])
        XCTAssertEqual(week.totalDuration, 24 * 3600)

        let nextWeek = TimeReport(entries: [session], period: .week, containing: monday, calendar: calendar)
        XCTAssertEqual(nextWeek.days.map(\.hours), [1, 0, 0, 0, 0, 0, 0])
    }

    func testMonthlyReportSplitsSessionsAtMonthBoundaryAndExcludesRunningTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let january = try date(in: calendar, month: 1, day: 31, hour: 23)
        let february = try date(in: calendar, month: 2, day: 1, hour: 2)
        var session = TimeEntry(description: "Overnight", projectID: nil, billable: true, start: january)
        session.timeInterval.end = february
        let running = TimeEntry(description: "Running", projectID: nil, billable: false, start: february)

        let first = TimeReport(entries: [session, running], period: .month, containing: january, calendar: calendar)
        let second = TimeReport(entries: [session, running], period: .month, containing: february, calendar: calendar)

        XCTAssertEqual(first.days.count, 31)
        XCTAssertEqual(first.days.last?.hours, 1)
        XCTAssertEqual(first.days.last?.sessions.map(\.entry), [session])
        XCTAssertEqual(first.totalDuration, 3600)
        XCTAssertEqual(second.days.count, 28)
        XCTAssertEqual(second.days.first?.hours, 2)
        XCTAssertEqual(second.days.first?.sessions.map(\.entry), [session])
        XCTAssertEqual(second.totalDuration, 7200)
    }

    func testDailySessionsKeepSeparateEntriesInStartOrder() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let start = try date(in: calendar, month: 11, day: 3, hour: 9)
        var first = TimeEntry(description: "Planning", projectID: UUID(), billable: false, start: start)
        first.timeInterval.end = start.addingTimeInterval(1800)
        var second = TimeEntry(description: "Planning", projectID: UUID(), billable: false,
                               start: start.addingTimeInterval(3600))
        second.timeInterval.end = start.addingTimeInterval(7200)

        let report = TimeReport(entries: [second, first], period: .week, containing: start, calendar: calendar)
        let day = try XCTUnwrap(report.days.first { calendar.isDate($0.date, inSameDayAs: start) })

        XCTAssertEqual(day.sessions.map(\.entry), [first, second])
        XCTAssertEqual(day.sessions.map(\.duration), [1800, 3600])
        XCTAssertEqual(day.hours, 1.5)
    }

    private func date(in calendar: Calendar, month: Int, day: Int, hour: Int) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: month, day: day, hour: hour)))
    }
}
