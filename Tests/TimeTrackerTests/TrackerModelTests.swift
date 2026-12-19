import AppKit
import TimeTrackerCore
import SwiftUI
import XCTest
@testable import TimeTracker

final class TrackerModelTests: XCTestCase {
    @MainActor
    func testInvoiceIsIssuedOnceAcrossModelsSharingTheStore() throws {
        let store = makeStore()
        let first = TrackerModel(store: store)
        first.reload()
        let issuer = BillingContact(name: "Business")
        let client = BillingClient(contact: BillingContact(name: "Client"), hourlyRate: 60, currency: "EUR")
        XCTAssertTrue(first.saveIssuer(issuer, replacing: first.billing.issuer))
        XCTAssertTrue(first.saveClient(client, replacing: nil))
        XCTAssertTrue(first.addProject(name: "Project", billable: true, clientID: client.id))
        let calendar = InvoiceFormatting.billingCalendar
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 9)))
        XCTAssertTrue(first.start(description: "Design", now: date))
        first.stop(now: date.addingTimeInterval(145_800))
        let month = BillingMonth(containing: date, calendar: calendar)
        let draft = try XCTUnwrap(first.invoiceDraft(clientID: client.id, month: month, calendar: calendar))
        XCTAssertEqual(InvoiceFormatting.duration(draft.totalSeconds), "40h30m")
        XCTAssertEqual(InvoiceFormatting.rate(draft.hourlyRate, currency: client.currency), "60 EUR/h")

        let second = TrackerModel(store: store)
        second.reload()
        XCTAssertTrue(first.issueInvoice(draft, calendar: calendar))
        XCTAssertFalse(second.issueInvoice(draft, calendar: calendar))

        let invoices = try XCTUnwrap(store.load().billing?.invoices)
        XCTAssertEqual(invoices.count, 1)
        XCTAssertEqual(invoices.first?.draft.totalAmount, 2430)
        XCTAssertEqual(second.billing.invoice(clientID: client.id, month: month), invoices.first)
    }

    @MainActor
    func testTimerAndProjectSurviveRelaunchAndRecentShortcutPreservesProject() throws {
        let store = makeStore()
        let first = TrackerModel(store: store)
        first.reload()
        XCTAssertTrue(first.addProject(name: "Website", billable: true))
        let projectID = try XCTUnwrap(first.selectedProjectID)
        let startedAt = Date(timeIntervalSince1970: 100)
        XCTAssertTrue(first.start(description: "  Design  ", now: startedAt))
        let runningID = try XCTUnwrap(first.running?.id)

        let relaunched = TrackerModel(store: store)
        relaunched.reload()
        XCTAssertEqual(relaunched.projects.first?.id, projectID)
        XCTAssertEqual(relaunched.running?.id, runningID)
        XCTAssertEqual(relaunched.running?.timeInterval.start, startedAt)
        XCTAssertTrue(relaunched.completed.isEmpty)

        let stoppedAt = startedAt.addingTimeInterval(300)
        relaunched.stop(now: stoppedAt)
        let stopped = try XCTUnwrap(relaunched.completed.first)
        XCTAssertEqual(stopped.description, "Design")
        XCTAssertEqual(stopped.timeInterval.end, stoppedAt)
        XCTAssertNil(relaunched.running)
        XCTAssertNil(try store.load().running)

        XCTAssertTrue(relaunched.addProject(name: "Other", billable: false))
        XCTAssertTrue(relaunched.start(description: stopped.description, copying: stopped, now: stoppedAt))
        XCTAssertEqual(relaunched.running?.projectID, projectID)
        XCTAssertEqual(relaunched.running?.billable, true)
        relaunched.stop(now: stoppedAt.addingTimeInterval(60))
        XCTAssertEqual(relaunched.completed.count, 2)
        XCTAssertEqual(try store.load().entries.count, 2)
    }

    @MainActor
    func testRenamingProjectPreservesItsIdentityAndEntries() throws {
        let store = makeStore()
        let model = TrackerModel(store: store)
        model.reload()
        XCTAssertTrue(model.addProject(name: "Website", billable: true))
        let project = try XCTUnwrap(model.projects.first)
        let start = Date(timeIntervalSince1970: 100)
        let end = start.addingTimeInterval(60)
        XCTAssertTrue(model.start(description: "Draft", now: start))
        model.stop(now: end)
        XCTAssertTrue(model.start(description: "Review", now: end))
        let entries = try store.load().entries

        XCTAssertFalse(model.editProject(project, name: " \n ", billable: project.billable, clientID: project.clientID, color: project.color))
        XCTAssertTrue(model.editProject(project, name: "  Documentation  ", billable: project.billable, clientID: project.clientID, color: project.color))
        XCTAssertEqual(model.projects.first?.name, "Documentation")
        XCTAssertEqual(model.selectedProjectID, project.id)
        XCTAssertEqual(model.running?.projectID, project.id)
        XCTAssertEqual(model.completed.first?.projectID, project.id)
        XCTAssertFalse(model.editProject(project, name: "Stale edit", billable: project.billable, clientID: project.clientID, color: project.color))

        let saved = try store.load()
        XCTAssertEqual(saved.projects.count, 1)
        XCTAssertEqual(saved.projects.first?.id, project.id)
        XCTAssertEqual(saved.projects.first?.name, "Documentation")
        XCTAssertEqual(saved.projects.first?.billable, true)
        XCTAssertEqual(saved.entries, entries)
    }

    @MainActor
    func testProjectColorPersistsAndCanBeResetToAutomatic() throws {
        let store = makeStore()
        let model = TrackerModel(store: store)
        model.reload()
        XCTAssertTrue(model.addProject(name: "Website", billable: false, color: .orange))
        let project = try XCTUnwrap(model.projects.first)
        XCTAssertEqual(model.projectColors[project.id], .orange)

        model.reload()
        XCTAssertEqual(model.projects.first?.color, .orange)
        XCTAssertTrue(model.editProject(project, name: project.name, billable: project.billable,
                                        clientID: project.clientID, color: .teal))
        XCTAssertEqual(model.projectColors[project.id], .teal)
        XCTAssertFalse(model.editProject(project, name: project.name, billable: project.billable,
                                         clientID: project.clientID, color: .red))
        let recolored = try XCTUnwrap(store.load().projects.first)
        XCTAssertEqual(recolored.color, .teal)

        XCTAssertTrue(model.editProject(recolored, name: recolored.name, billable: recolored.billable,
                                        clientID: recolored.clientID, color: nil))
        XCTAssertNil(try store.load().projects.first?.color)
        XCTAssertEqual(model.projectColors[project.id], .blue)
    }

    @MainActor
    func testUpdatingProjectBillableDefaultOnlyAffectsNewEntries() throws {
        let store = makeStore()
        let model = TrackerModel(store: store)
        model.reload()
        XCTAssertTrue(model.addProject(name: "Website", billable: true))
        let project = try XCTUnwrap(model.projects.first)
        XCTAssertTrue(model.start(description: "In progress"))
        let running = try XCTUnwrap(model.running)

        XCTAssertTrue(model.editProject(project, name: project.name, billable: false, clientID: project.clientID, color: project.color))
        XCTAssertFalse(model.editProject(project, name: "Stale edit", billable: true, clientID: project.clientID, color: project.color))
        XCTAssertEqual(model.running, running)
        model.stop()
        let completed = try XCTUnwrap(model.completed.first)
        XCTAssertTrue(completed.billable)

        XCTAssertTrue(model.start(description: "New entry"))
        XCTAssertEqual(model.running?.billable, false)
        XCTAssertEqual(model.running?.projectID, project.id)
        let savedProject = try XCTUnwrap(store.load().projects.first)
        XCTAssertEqual(savedProject.id, project.id)
        XCTAssertEqual(savedProject.name, project.name)
        XCTAssertFalse(savedProject.billable)
    }

    @MainActor
    func testExternalStoreChangesRefreshModelAndRequestSync() throws {
        let store = makeStore()
        var changeCount = 0
        let model = TrackerModel(store: store) { changeCount += 1 }
        model.reload()
        model.reloadIfStoreChanged()
        XCTAssertEqual(changeCount, 1)

        let externalTimer = try store.transaction {
            try $0.startTimer(description: "External timer", projectID: nil)
        }
        model.reloadIfStoreChanged()
        XCTAssertEqual(model.running, externalTimer)
        XCTAssertEqual(changeCount, 2)

        _ = try store.transaction { try $0.stopTimer(id: externalTimer.id) }
        model.reloadIfStoreChanged()
        XCTAssertNil(model.running)
        XCTAssertEqual(model.completed.first?.id, externalTimer.id)
        XCTAssertEqual(changeCount, 3)

        model.reloadIfStoreChanged()
        XCTAssertEqual(changeCount, 3)
    }

    @MainActor
    func testStaleModelCannotStartSecondTimerOrStopNewTimer() throws {
        let store = makeStore()
        let first = TrackerModel(store: store)
        let second = TrackerModel(store: store)
        first.reload()
        second.reload()

        XCTAssertTrue(first.start(description: "First"))
        XCTAssertFalse(second.start(description: "Duplicate"))
        XCTAssertEqual(second.running?.id, first.running?.id)

        first.stop()
        XCTAssertTrue(first.start(description: "Next"))
        second.stop()

        XCTAssertEqual(second.running?.id, first.running?.id)
        XCTAssertNotNil(second.error)
        XCTAssertEqual(try store.load().entries.count, 2)
    }

    @MainActor
    func testEditingAndDeletingCompletedEntriesPersistsWithoutOverwritingStaleCopies() throws {
        let store = makeStore()
        let model = TrackerModel(store: store)
        model.reload()
        let start = Date(timeIntervalSince1970: 3600)
        let end = start.addingTimeInterval(60)
        XCTAssertTrue(model.start(description: "Draft", now: start))
        let running = try XCTUnwrap(model.running)
        model.remove(running)
        XCTAssertEqual(model.running?.id, running.id)
        model.stop(now: end)
        let original = try XCTUnwrap(model.completed.first)

        XCTAssertTrue(model.addProject(name: "Website", billable: true))
        let projectID = try XCTUnwrap(model.selectedProjectID)
        XCTAssertFalse(model.edit(original, description: "Draft", projectID: nil, billable: false, start: end, end: start))
        let newStart = start.addingTimeInterval(-120)
        XCTAssertTrue(model.edit(original, description: "  Review  ", projectID: projectID,
                                 billable: true, start: newStart, end: end))
        let edited = try XCTUnwrap(store.load().entries.first)
        XCTAssertEqual(edited.id, original.id)
        XCTAssertEqual(edited.description, "Review")
        XCTAssertEqual(edited.projectID, projectID)
        XCTAssertTrue(edited.billable)
        XCTAssertEqual(edited.timeInterval.start, newStart)
        XCTAssertEqual(edited.timeInterval.end, end)

        model.remove(original)
        XCTAssertEqual(try store.load().entries, [edited])
        model.remove(edited)
        XCTAssertTrue(try store.load().entries.isEmpty)
    }

    @MainActor
    func testSimilarNamesGroupWithinTheSameProjectAndDay() {
        let day = Date(timeIntervalSince1970: 0)
        let project = UUID()
        let first = TimeEntry(description: "Résumé review", projectID: project, billable: false, start: day)
        let second = TimeEntry(description: " RESUME  REVIEW ", projectID: project, billable: true, start: day)
        let otherProject = TimeEntry(description: "Résumé review", projectID: UUID(), billable: false, start: day)
        let otherActivity = TimeEntry(description: "Design review", projectID: project, billable: false, start: day)

        let groups = EntryHistoryView.Activity.groups(for: [first, otherProject, second, otherActivity], on: day)
        XCTAssertEqual(groups.map(\.entries), [[first, second], [otherProject], [otherActivity]])
        let nextDay = day.addingTimeInterval(86400)
        XCTAssertNotEqual(groups.first?.id, EntryHistoryView.Activity.Key(day: nextDay, entry: first))
    }

    @MainActor
    func testCompletedEntriesRemainVisibleWhileIdleAndRunning() {
        _ = NSApplication.shared
        for running in [false, true] {
            let emptyModel = makeModel()
            let model = makeModel()
            let now = Date()
            for index in 0..<4 {
                let start = now.addingTimeInterval(Double(index) * 120)
                model.start(description: "Activity \(index)", now: start)
                model.stop(now: start.addingTimeInterval(60))
            }
            if running {
                emptyModel.start(description: "Current")
                model.start(description: "Current")
            }
            let emptyHeight = NSHostingView(rootView: TrackerView(model: emptyModel)).fittingSize.height
            XCTAssertEqual(model.completed.count, 4)
            XCTAssertEqual(model.running != nil, running)
            let height = NSHostingView(rootView: TrackerView(model: model)).fittingSize.height
            XCTAssertGreaterThan(height, emptyHeight, "History should add rows even while tracking")
        }
    }

    @MainActor
    private func makeModel() -> TrackerModel {
        let model = TrackerModel(store: makeStore())
        model.reload()
        return model
    }

    @MainActor
    func testRenamingRunningTimerKeepsItRunningAndSurvivesRelaunch() throws {
        let store = makeStore()
        let model = TrackerModel(store: store)
        model.reload()
        let startedAt = Date(timeIntervalSince1970: 100)
        XCTAssertTrue(model.start(description: "Draft", now: startedAt))
        let runningID = try XCTUnwrap(model.running?.id)

        XCTAssertTrue(model.renameRunning(to: "  Write proposal  "))
        XCTAssertEqual(model.running?.id, runningID)
        XCTAssertEqual(model.running?.description, "Write proposal")
        XCTAssertEqual(model.running?.timeInterval.start, startedAt)
        XCTAssertNil(model.running?.timeInterval.end)

        XCTAssertFalse(model.renameRunning(to: "   "))
        XCTAssertEqual(model.running?.description, "Write proposal")

        let relaunched = TrackerModel(store: store)
        relaunched.reload()
        XCTAssertEqual(relaunched.running?.description, "Write proposal")
        relaunched.stop(now: startedAt.addingTimeInterval(60))
        XCTAssertEqual(relaunched.completed.first?.description, "Write proposal")
    }

    @MainActor
    func testRenamingTimerStoppedElsewhereFails() throws {
        let store = makeStore()
        let model = TrackerModel(store: store)
        model.reload()
        XCTAssertTrue(model.start(description: "Draft"))
        let runningID = try XCTUnwrap(model.running?.id)
        _ = try store.transaction { try $0.stopTimer(id: runningID) }

        XCTAssertFalse(model.renameRunning(to: "Renamed"))
        XCTAssertNil(model.running)
        XCTAssertEqual(model.completed.first?.description, "Draft")
        XCTAssertNotNil(model.error)
    }

    private func makeStore() -> LocalStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return LocalStore(fileURL: directory.appendingPathComponent("tracking.json"))
    }
}
