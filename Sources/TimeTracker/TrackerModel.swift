import TimeTrackerCore
import Combine
import Foundation

@MainActor
final class TrackerModel: ObservableObject {
    @Published private(set) var running: TimeEntry?
    @Published private(set) var completed: [TimeEntry] = []
    @Published private var storedProjects: [Project] = []
    @Published private(set) var billing = BillingData()
    @Published var selectedProjectID: UUID?
    @Published private(set) var isLoaded = false
    @Published private(set) var error: String?

    private let store: LocalStore
    private let onDataChange: () -> Void
    private var observedVersion: LocalStore.FileVersion?
    private var appliedData: TrackingData?

    init(store: LocalStore = LocalStore(), onDataChange: @escaping () -> Void = {}) {
        self.store = store
        self.onDataChange = onDataChange
    }

    var projects: [Project] {
        storedProjects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var projectColors: ProjectColors { ProjectColors(projects: storedProjects) }

    func reload() {
        loadStore(onlyIfChanged: false)
    }

    func reloadIfStoreChanged() {
        loadStore(onlyIfChanged: true)
    }

    private func loadStore(onlyIfChanged: Bool) {
        do {
            // Capture the version before reading so a replacement during the load is checked again.
            let version = try store.fileVersion()
            guard !onlyIfChanged || !isLoaded || observedVersion != version else { return }
            let data = try store.load()
            observedVersion = version
            guard !onlyIfChanged || !isLoaded || appliedData != data else { return }
            apply(data)
            error = nil
        } catch {
            isLoaded = false
            self.error = "Couldn’t load local tracking data. \(error.localizedDescription)"
        }
    }

    @discardableResult
    func start(description: String, copying entry: TimeEntry? = nil, now: Date = Date()) -> Bool {
        guard entry != nil || !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let projectID = selectedProjectID
        return update { try $0.startTimer(description: description, projectID: projectID, copying: entry, now: now) }
    }

    @discardableResult
    func renameRunning(to description: String) -> Bool {
        guard let running else { return false }
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != running.description else { return true }
        return update { try $0.renameRunningTimer(id: running.id, description: trimmed) }
    }

    func stop(now: Date = Date()) {
        guard let running else { return }
        update { try $0.stopTimer(id: running.id, now: now) }
    }

    func edit(_ entry: TimeEntry, description: String, projectID: UUID?, billable: Bool,
              start: Date, end: Date) -> Bool {
        update { try $0.editEntry(entry, description: description, projectID: projectID, billable: billable,
                                  start: start, end: end) }
    }

    func remove(_ entry: TimeEntry) {
        update { try $0.removeEntry(entry) }
    }

    @discardableResult
    func addProject(name: String, billable: Bool, clientID: UUID? = nil, color: ProjectColor? = nil) -> Bool {
        var created: Project?
        guard update({ created = try $0.addProject(name: name, billable: billable, clientID: clientID, color: color) })
        else { return false }
        selectedProjectID = created?.id
        return true
    }

    func editProject(_ project: Project, name: String, billable: Bool, clientID: UUID?, color: ProjectColor?) -> Bool {
        update { try $0.editProject(project, name: name, billable: billable, clientID: clientID, color: color) }
    }

    func saveClient(_ client: BillingClient, replacing original: BillingClient?) -> Bool {
        update { try $0.saveClient(client, replacing: original) }
    }

    func saveIssuer(_ issuer: BillingContact, replacing original: BillingContact) -> Bool {
        update { try $0.saveIssuer(issuer, replacing: original) }
    }

    func invoiceDraft(clientID: UUID, month: BillingMonth, calendar: Calendar) -> InvoiceDraft? {
        billing.draft(clientID: clientID, month: month, calendar: calendar,
                      projects: storedProjects, entries: completed)
    }

    func issueInvoice(_ draft: InvoiceDraft, calendar: Calendar) -> Bool {
        update { try $0.issueInvoice(draft, calendar: calendar) }
    }

    @discardableResult
    private func update(_ change: (inout TrackingData) throws -> Void) -> Bool {
        guard isLoaded else { return false }
        do {
            apply(try store.update(change))
            error = nil
            return true
        } catch let conflict as TrackingError {
            reload()
            if isLoaded { error = conflict.localizedDescription }
        } catch let conflict as BillingError {
            reload()
            if isLoaded { error = conflict.localizedDescription }
        } catch {
            self.error = "Couldn’t save local tracking data. \(error.localizedDescription)"
        }
        return false
    }

    private func apply(_ data: TrackingData) {
        appliedData = data
        running = data.running
        completed = data.entries.filter { !$0.isRunning }.sorted {
            $0.timeInterval.start > $1.timeInterval.start
        }
        storedProjects = data.projects
        billing = data.billing ?? BillingData()
        if !storedProjects.contains(where: { $0.id == selectedProjectID }) { selectedProjectID = nil }
        isLoaded = true
        onDataChange()
    }
}
