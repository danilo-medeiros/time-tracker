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

    init(store: LocalStore = LocalStore(), onDataChange: @escaping () -> Void = {}) {
        self.store = store
        self.onDataChange = onDataChange
    }

    var projects: [Project] {
        storedProjects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var projectColors: ProjectColors { ProjectColors(projects: storedProjects) }

    func reload() {
        do {
            apply(try store.load())
            error = nil
        } catch {
            isLoaded = false
            self.error = "Couldn’t load local tracking data. \(error.localizedDescription)"
        }
    }

    @discardableResult
    func start(description: String, copying entry: TimeEntry? = nil, now: Date = Date()) -> Bool {
        let description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !description.isEmpty || entry != nil else { return false }
        guard description.count <= 3000 else {
            error = "Descriptions can contain up to 3,000 characters."
            return false
        }

        let projectID = entry == nil ? selectedProjectID : entry?.projectID
        return update { data in
            guard data.running == nil else { throw TrackingError.timerAlreadyRunning }
            let project = data.projects.first { $0.id == projectID }
            data.entries.append(TimeEntry(description: description, projectID: projectID,
                                          billable: entry?.billable ?? project?.billable ?? false,
                                          start: now))
        }
    }

    func stop(now: Date = Date()) {
        guard let running else { return }
        update { data in
            guard let index = data.entries.firstIndex(where: { $0.id == running.id && $0.isRunning })
            else { throw TrackingError.timerAlreadyStopped }
            data.entries[index].timeInterval.end = max(now, running.timeInterval.start)
        }
    }

    func edit(_ entry: TimeEntry, description: String, projectID: UUID?, billable: Bool,
              start: Date, end: Date) -> Bool {
        let description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !description.isEmpty || entry.description.isEmpty else {
            error = "Enter an activity name."
            return false
        }
        guard description.count <= 3000 else {
            error = "Descriptions can contain up to 3,000 characters."
            return false
        }
        guard end >= start else {
            error = "The end time must be on or after the start time."
            return false
        }
        return update { data in
            let index = try completedIndex(of: entry, in: data)
            data.entries[index].description = description
            data.entries[index].projectID = projectID
            data.entries[index].billable = billable
            data.entries[index].timeInterval.start = start
            data.entries[index].timeInterval.end = end
        }
    }

    func remove(_ entry: TimeEntry) {
        update { data in
            let index = try completedIndex(of: entry, in: data)
            data.entries.remove(at: index)
        }
    }

    private func completedIndex(of entry: TimeEntry, in data: TrackingData) throws -> Int {
        guard !entry.isRunning, let index = data.entries.firstIndex(of: entry) else {
            throw TrackingError.entryChanged
        }
        return index
    }

    @discardableResult
    func addProject(name: String, billable: Bool, clientID: UUID? = nil, color: ProjectColor? = nil) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        let project = Project(name: name, billable: billable, clientID: clientID, color: color)
        guard update({ data in
            try Self.validateClient(clientID, in: data)
            data.projects.append(project)
        }) else { return false }
        selectedProjectID = project.id
        return true
    }

    func editProject(_ project: Project, name: String, billable: Bool, clientID: UUID?, color: ProjectColor?) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        return update { data in
            guard let index = data.projects.firstIndex(where: { $0.id == project.id })
            else { throw TrackingError.projectChanged }
            let current = data.projects[index]
            guard current.name == project.name || current.name == name,
                  current.billable == project.billable || current.billable == billable,
                  current.clientID == project.clientID || current.clientID == clientID,
                  current.color == project.color || current.color == color
            else { throw TrackingError.projectChanged }
            try Self.validateClient(clientID, in: data)
            data.projects[index].name = name
            data.projects[index].billable = billable
            data.projects[index].clientID = clientID
            data.projects[index].color = color
        }
    }

    private static func validateClient(_ id: UUID?, in data: TrackingData) throws {
        if let id, data.billing?.clients.contains(where: { $0.id == id }) != true {
            throw BillingError.clientChanged
        }
    }

    func saveClient(_ client: BillingClient, replacing original: BillingClient?) -> Bool {
        guard !client.contact.name.isEmpty, Locale.commonISOCurrencyCodes.contains(client.currency),
              client.hourlyRate.map({ !$0.isNaN && $0 > 0 }) ?? true
        else {
            error = BillingError.invalidDetails.localizedDescription
            return false
        }
        return update { data in
            var billing = data.billing ?? BillingData()
            if let original {
                guard let index = billing.clients.firstIndex(where: { $0.id == client.id }),
                      billing.clients[index] == original || billing.clients[index] == client
                else { throw BillingError.clientChanged }
                billing.clients[index] = client
            } else {
                guard !billing.clients.contains(where: { $0.id == client.id }) else { throw BillingError.clientChanged }
                billing.clients.append(client)
            }
            data.billing = billing
        }
    }

    func saveIssuer(_ issuer: BillingContact, replacing original: BillingContact) -> Bool {
        guard !issuer.name.isEmpty else { return false }
        return update { data in
            var billing = data.billing ?? BillingData()
            guard billing.issuer == original || billing.issuer == issuer else { throw BillingError.issuerChanged }
            billing.issuer = issuer
            data.billing = billing
        }
    }

    func invoiceDraft(clientID: UUID, month: BillingMonth, calendar: Calendar) -> InvoiceDraft? {
        billing.draft(clientID: clientID, month: month, calendar: calendar,
                      projects: storedProjects, entries: completed)
    }

    func issueInvoice(_ draft: InvoiceDraft, calendar: Calendar) -> Bool {
        update { data in
            var billing = data.billing ?? BillingData()
            try billing.issue(draft, calendar: calendar, projects: data.projects, entries: data.entries)
            data.billing = billing
        }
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

    private enum TrackingError: LocalizedError {
        case timerAlreadyRunning
        case timerAlreadyStopped
        case entryChanged
        case projectChanged

        var errorDescription: String? {
            switch self {
            case .timerAlreadyRunning: return "A timer is already running."
            case .timerAlreadyStopped: return "That timer has already stopped."
            case .entryChanged: return "That entry changed or was removed. Reopen it from the list."
            case .projectChanged: return "That project changed or was removed. Reopen it from the list."
            }
        }
    }
}
