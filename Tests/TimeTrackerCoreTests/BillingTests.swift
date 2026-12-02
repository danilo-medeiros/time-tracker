import Foundation
import TimeTrackerCore
import XCTest

final class BillingTests: XCTestCase {
    func testMonthlyDraftIncludesOnlyBillableTimeAndGroupsByProjectAndTask() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Lisbon"))
        let decemberStart = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        let november = BillingMonth(containing: decemberStart.addingTimeInterval(-1), calendar: calendar)
        let december = BillingMonth(containing: decemberStart, calendar: calendar)
        let client = BillingClient(contact: BillingContact(name: "Hourly Client"), hourlyRate: 60, currency: "EUR")
        let flat = BillingClient(contact: BillingContact(name: "Flat Client"), hourlyRate: nil, currency: "EUR")
        let primary = Project(name: "Alpha", billable: false, clientID: client.id)
        let secondary = Project(name: "Beta", billable: true, clientID: client.id)
        let excluded = Project(name: "Flat", billable: true, clientID: flat.id)
        let projects = [primary, secondary, excluded]
        var billing = BillingData()
        billing.clients = [client, flat]
        let review = entry("Résumé review", project: primary, start: decemberStart.addingTimeInterval(-7200), seconds: 1800)
        let overnight = entry(" RESUME  REVIEW ", project: primary, start: decemberStart.addingTimeInterval(-1800), seconds: 3600)
        let prep = entry("Alpha preparation", project: primary, start: review.timeInterval.start, seconds: 900)
        let parallel = entry("Résumé review", project: secondary, start: decemberStart.addingTimeInterval(-7200), seconds: 1801)
        let entries = [
            review, overnight, prep, parallel,
            entry("Non-billable", project: secondary, start: review.timeInterval.start, seconds: 1800, billable: false),
            entry("Running", project: primary, start: review.timeInterval.start, seconds: nil),
            entry("Flat fee", project: excluded, start: review.timeInterval.start, seconds: 1800),
            entry("Next month", project: primary, start: decemberStart, seconds: 1800)
        ]

        let draft = try XCTUnwrap(billing.draft(clientID: client.id, month: november, calendar: calendar,
                                                projects: projects, entries: entries))
        XCTAssertEqual(Set(draft.entryIDs), [review.id, overnight.id, prep.id, parallel.id])
        XCTAssertEqual(draft.sections.map(\.project), ["Alpha", "Beta"])
        XCTAssertEqual(draft.sections.map { $0.linesByDescendingAmount.map(\.task) },
                       [["Résumé review", "Alpha preparation"], ["Résumé review"]])
        XCTAssertEqual(draft.sections.flatMap(\.linesByDescendingAmount).map(\.seconds), [3600, 900, 1801])
        XCTAssertEqual(draft.totalSeconds, 6301)
        XCTAssertEqual(draft.totalAmount, Decimal(string: "105.02"))
        XCTAssertNil(billing.draft(clientID: flat.id, month: november, calendar: calendar, projects: projects, entries: entries))

        let next = try XCTUnwrap(billing.draft(clientID: client.id, month: december, calendar: calendar,
                                               projects: projects, entries: entries))
        XCTAssertEqual(next.totalSeconds, 3600)
        XCTAssertEqual(next.totalAmount, 60)
    }

    func testIssuedInvoiceIsFrozenAndCannotBeDuplicated() throws {
        let calendar = Calendar(identifier: .gregorian)
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 10)))
        let month = BillingMonth(containing: date, calendar: calendar)
        let issuer = BillingContact(name: "Original Business")
        let client = BillingClient(contact: BillingContact(name: "Original Client"), hourlyRate: 75, currency: "EUR")
        let project = Project(name: "Original Project", billable: true, clientID: client.id)
        let original = entry("Review", project: project, start: date, seconds: 3600)
        var billing = BillingData()
        billing.issuer = issuer
        billing.clients = [client]
        let draft = try XCTUnwrap(billing.draft(clientID: client.id, month: month, calendar: calendar,
                                                projects: [project], entries: [original]))
        var edited = original
        edited.description = "Edited before issuing"
        XCTAssertThrowsError(try billing.issue(draft, calendar: calendar, projects: [project], entries: [edited]))
        try billing.issue(draft, calendar: calendar, projects: [project], entries: [original], now: date)
        XCTAssertThrowsError(try billing.issue(draft, calendar: calendar, projects: [project], entries: [original]))
        billing.clients[0] = BillingClient(id: client.id, contact: BillingContact(name: "New Name"), hourlyRate: 90, currency: "EUR")
        billing.issuer = BillingContact(name: "New Business")

        let saved = try JSONDecoder().decode(BillingData.self, from: JSONEncoder().encode(billing))
        let invoice = try XCTUnwrap(saved.invoice(clientID: client.id, month: month))
        XCTAssertEqual(invoice.number, "INV-0001")
        XCTAssertEqual(invoice.draft, draft)
        XCTAssertEqual(invoice.draft.totalAmount, 75)
    }

    func testOldTrackingDataDecodesWithoutClientOrBillingFields() throws {
        let json = """
        {"projects":[{"id":"DE018671-0C4C-4FA9-9EA0-23E840B545E7","name":"Existing","billable":true}],"entries":[]}
        """
        let data = try JSONDecoder().decode(TrackingData.self, from: Data(json.utf8))
        XCTAssertNil(data.projects.first?.clientID)
        XCTAssertNil(data.projects.first?.color)
        XCTAssertNil(data.billing)
    }

    private func entry(_ name: String, project: Project, start: Date, seconds: Double?, billable: Bool = true) -> TimeEntry {
        var entry = TimeEntry(description: name, projectID: project.id, billable: billable, start: start)
        entry.timeInterval.end = seconds.map(start.addingTimeInterval)
        return entry
    }
}
