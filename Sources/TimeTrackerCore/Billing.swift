import Foundation

public struct BillingContact: Codable, Equatable {
    public let name: String
    public let details: String

    public init(name: String = "", details: String = "") {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct BillingClient: Codable, Equatable, Identifiable {
    public let id: UUID
    public let contact: BillingContact
    public let hourlyRate: Decimal?
    public let currency: String

    public init(id: UUID = UUID(), contact: BillingContact, hourlyRate: Decimal?, currency: String) {
        self.id = id
        self.contact = contact
        self.hourlyRate = hourlyRate
        self.currency = currency
    }
}

public struct BillingMonth: Codable, Equatable {
    public let year: Int
    public let month: Int

    public init?(year: Int, month: Int) {
        guard (1...9999).contains(year), (1...12).contains(month) else { return nil }
        self.year = year
        self.month = month
    }

    public init(containing date: Date, calendar: Calendar) {
        year = calendar.component(.year, from: date)
        month = calendar.component(.month, from: date)
    }

    public func interval(in calendar: Calendar) -> DateInterval? {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return nil }
        return calendar.dateInterval(of: .month, for: date)
    }
}

public struct InvoiceDraft: Codable, Equatable {
    public struct Line: Codable, Equatable, Identifiable {
        public let id: String
        public let task: String
        public let seconds: TimeInterval
        public let amount: Decimal
    }

    public struct Section: Codable, Equatable, Identifiable {
        public let id: UUID
        public let project: String
        public let lines: [Line]

        public var linesByDescendingAmount: [Line] { lines.sorted { $0.amount > $1.amount } }
    }

    public let client: BillingClient
    public let issuer: BillingContact
    public let month: BillingMonth
    public let hourlyRate: Decimal
    public let sections: [Section]
    public let entryIDs: [UUID]

    public var totalSeconds: TimeInterval { sections.flatMap(\.lines).reduce(0) { $0 + $1.seconds } }
    public var totalAmount: Decimal { sections.flatMap(\.lines).reduce(0) { $0 + $1.amount } }
}

public struct IssuedInvoice: Codable, Equatable {
    public let sequence: Int
    public let issuedAt: Date
    public let timeZoneIdentifier: String
    public let draft: InvoiceDraft

    public var number: String { "INV-" + String(format: "%04d", sequence) }
}

public enum BillingError: LocalizedError {
    case clientChanged
    case issuerChanged
    case draftChanged
    case invoiceAlreadyIssued
    case invalidDetails

    public var errorDescription: String? {
        switch self {
        case .clientChanged: return "This client changed. Reopen the client to edit the latest details."
        case .issuerChanged: return "Your business details changed. Reopen the form to edit the latest details."
        case .draftChanged: return "This draft changed. Review the updated invoice before issuing it."
        case .invoiceAlreadyIssued: return "An invoice has already been issued for this client and month."
        case .invalidDetails: return "Check the billing name, hourly rate, and currency."
        }
    }
}

public struct BillingData: Codable, Equatable {
    public var issuer = BillingContact()
    public var clients: [BillingClient] = []
    public private(set) var invoices: [IssuedInvoice] = []

    public init() {}

    public func invoice(clientID: UUID, month: BillingMonth) -> IssuedInvoice? {
        invoices.first { $0.draft.client.id == clientID && $0.draft.month == month }
    }

    public func draft(clientID: UUID, month: BillingMonth, calendar: Calendar,
                      projects: [Project], entries: [TimeEntry]) -> InvoiceDraft? {
        guard let client = clients.first(where: { $0.id == clientID }), let rate = client.hourlyRate,
              let interval = month.interval(in: calendar) else { return nil }
        let clientProjects = projects.filter { $0.clientID == clientID }
        let projectIDs = Set(clientProjects.map(\.id))
        let billedIDs = Set(invoices.filter { $0.draft.month == month }.flatMap { $0.draft.entryIDs })
        let money = NumberFormatter()
        money.numberStyle = .currency
        money.currencyCode = client.currency
        let scale = money.maximumFractionDigits

        var entryIDs: [UUID] = []
        var tasksByProject: [UUID: [String: (name: String, seconds: TimeInterval)]] = [:]
        for entry in entries.sorted(by: { $0.timeInterval.start < $1.timeInterval.start }) {
            guard entry.billable, let projectID = entry.projectID, projectIDs.contains(projectID),
                  !billedIDs.contains(entry.id), let end = entry.timeInterval.end else { continue }
            let start = max(entry.timeInterval.start, interval.start)
            let seconds = min(end, interval.end).timeIntervalSince(start)
            guard seconds > 0 else { continue }
            let key = entry.normalizedDescription
            let previous = tasksByProject[projectID]?[key]
            tasksByProject[projectID, default: [:]][key] = (previous?.name ?? entry.title, (previous?.seconds ?? 0) + seconds)
            entryIDs.append(entry.id)
        }

        let sections = clientProjects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .compactMap { project -> InvoiceDraft.Section? in
                guard let tasks = tasksByProject[project.id] else { return nil }
                let lines = tasks.map { key, task -> InvoiceDraft.Line in
                    var exact = Decimal(task.seconds) * rate / 3600
                    var amount = Decimal.zero
                    NSDecimalRound(&amount, &exact, scale, .plain)
                    return InvoiceDraft.Line(id: key, task: task.name, seconds: task.seconds, amount: amount)
                }.sorted { $0.task.localizedStandardCompare($1.task) == .orderedAscending }
                return InvoiceDraft.Section(id: project.id, project: project.name, lines: lines)
            }
        let sortedIDs = entryIDs.sorted { $0.uuidString < $1.uuidString }
        return InvoiceDraft(client: client, issuer: issuer, month: month, hourlyRate: rate,
                            sections: sections, entryIDs: sortedIDs)
    }

    @discardableResult
    public mutating func issue(_ draft: InvoiceDraft, calendar: Calendar,
                               projects: [Project], entries: [TimeEntry], now: Date = Date()) throws -> IssuedInvoice {
        let clientID = draft.client.id
        guard invoice(clientID: clientID, month: draft.month) == nil else { throw BillingError.invoiceAlreadyIssued }
        guard !draft.issuer.name.isEmpty, !draft.entryIDs.isEmpty,
              draft == self.draft(clientID: clientID, month: draft.month, calendar: calendar,
                                 projects: projects, entries: entries) else { throw BillingError.draftChanged }
        let next = (invoices.last?.sequence ?? 0) + 1
        let invoice = IssuedInvoice(sequence: next, issuedAt: now,
                                    timeZoneIdentifier: calendar.timeZone.identifier, draft: draft)
        invoices.append(invoice)
        return invoice
    }
}
