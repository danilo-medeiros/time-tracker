import Foundation

public enum TrackingError: LocalizedError {
    case timerAlreadyRunning
    case timerAlreadyStopped
    case entryChanged
    case projectChanged
    case missingDescription
    case descriptionTooLong
    case invalidInterval
    case missingProjectName

    public var errorDescription: String? {
        switch self {
        case .timerAlreadyRunning: return "A timer is already running."
        case .timerAlreadyStopped: return "That timer has already stopped."
        case .entryChanged: return "That entry changed or was removed. Reopen it from the list."
        case .projectChanged: return "That project changed or was removed. Reopen it from the list."
        case .missingDescription: return "Enter an activity name."
        case .descriptionTooLong: return "Descriptions can contain up to 3,000 characters."
        case .invalidInterval: return "The end time must be on or after the start time."
        case .missingProjectName: return "Enter a project name."
        }
    }
}

public extension TrackingData {
    @discardableResult
    mutating func startTimer(description: String, projectID: UUID?, copying entry: TimeEntry? = nil,
                             now: Date = Date()) throws -> TimeEntry {
        let description = try Self.validDescription(description, allowEmpty: entry != nil)
        guard running == nil else { throw TrackingError.timerAlreadyRunning }
        let projectID = entry == nil ? projectID : entry?.projectID
        let result = TimeEntry(description: description, projectID: projectID,
                               billable: entry?.billable ?? projectDefaultBillable(projectID), start: now)
        entries.append(result)
        return result
    }

    @discardableResult
    mutating func stopTimer(id: UUID, now: Date = Date()) throws -> TimeEntry {
        guard let index = entries.firstIndex(where: { $0.id == id && $0.isRunning }) else {
            throw TrackingError.timerAlreadyStopped
        }
        entries[index].timeInterval.end = max(now, entries[index].timeInterval.start)
        return entries[index]
    }

    @discardableResult
    mutating func renameRunningTimer(id: UUID, description: String) throws -> TimeEntry {
        guard let index = entries.firstIndex(where: { $0.id == id && $0.isRunning }) else {
            throw TrackingError.timerAlreadyStopped
        }
        entries[index].description = try Self.validDescription(
            description, allowEmpty: entries[index].description.isEmpty)
        return entries[index]
    }

    @discardableResult
    mutating func recordEntry(description: String, projectID: UUID?, billable: Bool?,
                              start: Date, end: Date) throws -> TimeEntry {
        let description = try Self.validDescription(description)
        guard end >= start else { throw TrackingError.invalidInterval }
        var entry = TimeEntry(description: description, projectID: projectID,
                              billable: billable ?? projectDefaultBillable(projectID), start: start)
        entry.timeInterval.end = end
        entries.append(entry)
        return entry
    }

    @discardableResult
    mutating func editEntry(_ entry: TimeEntry, description: String, projectID: UUID?, billable: Bool,
                            start: Date, end: Date) throws -> TimeEntry {
        let description = try Self.validDescription(description, allowEmpty: entry.description.isEmpty)
        guard end >= start else { throw TrackingError.invalidInterval }
        let index = try completedIndex(of: entry)
        entries[index].description = description
        entries[index].projectID = projectID
        entries[index].billable = billable
        entries[index].timeInterval.start = start
        entries[index].timeInterval.end = end
        return entries[index]
    }

    mutating func removeEntry(_ entry: TimeEntry) throws {
        entries.remove(at: try completedIndex(of: entry))
    }

    @discardableResult
    mutating func addProject(name: String, billable: Bool, clientID: UUID?, color: ProjectColor?) throws -> Project {
        let name = try Self.validProjectName(name)
        try validateClient(clientID)
        let project = Project(name: name, billable: billable, clientID: clientID, color: color)
        projects.append(project)
        return project
    }

    @discardableResult
    mutating func editProject(_ project: Project, name: String, billable: Bool,
                              clientID: UUID?, color: ProjectColor?) throws -> Project {
        let name = try Self.validProjectName(name)
        guard let index = projects.firstIndex(where: { $0.id == project.id }) else {
            throw TrackingError.projectChanged
        }
        let current = projects[index]
        guard current.name == project.name || current.name == name,
              current.billable == project.billable || current.billable == billable,
              current.clientID == project.clientID || current.clientID == clientID,
              current.color == project.color || current.color == color else {
            throw TrackingError.projectChanged
        }
        try validateClient(clientID)
        projects[index].name = name
        projects[index].billable = billable
        projects[index].clientID = clientID
        projects[index].color = color
        return projects[index]
    }

    mutating func saveClient(_ client: BillingClient, replacing original: BillingClient?) throws {
        guard !client.contact.name.isEmpty, Locale.commonISOCurrencyCodes.contains(client.currency),
              client.hourlyRate.map({ !$0.isNaN && $0 > 0 }) ?? true else {
            throw BillingError.invalidDetails
        }
        var billing = billing ?? BillingData()
        if let original {
            guard let index = billing.clients.firstIndex(where: { $0.id == client.id }),
                  billing.clients[index] == original || billing.clients[index] == client else {
                throw BillingError.clientChanged
            }
            billing.clients[index] = client
        } else {
            guard !billing.clients.contains(where: { $0.id == client.id }) else {
                throw BillingError.clientChanged
            }
            billing.clients.append(client)
        }
        self.billing = billing
    }

    mutating func saveIssuer(_ issuer: BillingContact, replacing original: BillingContact) throws {
        guard !issuer.name.isEmpty else { throw BillingError.invalidDetails }
        var billing = billing ?? BillingData()
        guard billing.issuer == original || billing.issuer == issuer else { throw BillingError.issuerChanged }
        billing.issuer = issuer
        self.billing = billing
    }

    @discardableResult
    mutating func issueInvoice(_ draft: InvoiceDraft, calendar: Calendar) throws -> IssuedInvoice {
        var billing = billing ?? BillingData()
        let invoice = try billing.issue(draft, calendar: calendar, projects: projects, entries: entries)
        self.billing = billing
        return invoice
    }

    private func projectDefaultBillable(_ id: UUID?) -> Bool {
        projects.first { $0.id == id }?.billable ?? false
    }

    private func completedIndex(of entry: TimeEntry) throws -> Int {
        guard !entry.isRunning, let index = entries.firstIndex(of: entry) else {
            throw TrackingError.entryChanged
        }
        return index
    }

    private func validateClient(_ id: UUID?) throws {
        if let id, billing?.clients.contains(where: { $0.id == id }) != true {
            throw BillingError.clientChanged
        }
    }

    private static func validDescription(_ value: String, allowEmpty: Bool = false) throws -> String {
        let description = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard allowEmpty || !description.isEmpty else { throw TrackingError.missingDescription }
        guard description.count <= 3000 else { throw TrackingError.descriptionTooLong }
        return description
    }

    private static func validProjectName(_ value: String) throws -> String {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw TrackingError.missingProjectName }
        return name
    }
}
