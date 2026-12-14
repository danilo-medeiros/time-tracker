import Foundation
import MCP
import TimeTrackerCore

struct TimeTrackerTools: Sendable {
    let store: LocalStore

    func call(_ request: CallTool.Parameters) -> CallTool.Result {
        do {
            guard let name = ToolName(rawValue: request.name) else {
                throw ToolFailure(code: "unknown_tool", message: "Unknown tool '\(request.name)'.")
            }
            let arguments = try ToolArguments(request.arguments ?? [:], tool: name)
            return try result(run(name, arguments))
        } catch {
            let failure = Self.failure(for: error)
            return CallTool.Result(content: [.text(text: failure.message, annotations: nil, _meta: nil)],
                                   structuredContent: ["code": .string(failure.code), "message": .string(failure.message)],
                                   isError: true)
        }
    }

    private func run(_ tool: ToolName, _ args: ToolArguments) throws -> Value {
        if tool.definition.annotations.readOnlyHint == true {
            return try read(tool, args, data: store.load())
        }
        return try store.transaction { try write(tool, args, data: &$0) }
    }

    private func read(_ tool: ToolName, _ args: ToolArguments, data: TrackingData) throws -> Value {
        let billing = data.billing ?? BillingData()
        switch tool {
        case .getRunningTimer:
            guard let timer = data.running else { return ["timer": .null] }
            return ["timer": try ToolOutput.entry(timer),
                    "elapsed_seconds": .double(max(0, Date().timeIntervalSince(timer.timeInterval.start)))]
        case .listEntries:
            let from = try args.timestamp("from")
            let to = try args.timestamp("to")
            if let from, let to, from >= to { throw ToolFailure.invalid("'from' must be before 'to'.") }
            let query = try args.text("query")?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let entries = try filteredEntries(args, in: data).filter { entry in
                guard let end = entry.timeInterval.end else { return false }
                if let from, end < from || (end == from && entry.timeInterval.start < end) { return false }
                if let to, entry.timeInterval.start >= to { return false }
                guard let query, !query.isEmpty else { return true }
                return entry.description.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }.sorted {
                let left = $0.timeInterval.start
                let right = $1.timeInterval.start
                return left == right ? $0.id.uuidString < $1.id.uuidString : left > right
            }
            return try args.page(entries, key: "entries", encode: ToolOutput.entry)
        case .getEntry:
            return ["entry": try ToolOutput.entry(entry(args.requiredID(), in: data))]
        case .listRecentActivities:
            let limit = try args.integer("limit", range: 1...100, fallback: 10)
            let recent = TimeEntry.recent(data.entries, limit: limit)
            return ["activities": .array(try recent.map(ToolOutput.entry))]
        case .listProjects:
            let projects = data.projects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return ["projects": .array(try projects.map(ToolOutput.project))]
        case .getTimeReport:
            return try report(args, data: data)
        case .listClients:
            return ["clients": .array(try billing.clients.map(ToolOutput.client))]
        case .getIssuer:
            return ["issuer": try ToolOutput.issuer(billing.issuer)]
        case .previewInvoice:
            let (draft, calendar) = try invoiceDraft(args, data: data)
            return ["draft": ToolOutput.draft(draft), "time_zone": .string(calendar.timeZone.identifier),
                    "revision": .string(try ToolOutput.revision(draft, context: calendar.timeZone.identifier)),
                    "can_issue": .bool(!draft.issuer.name.isEmpty && !draft.entryIDs.isEmpty)]
        case .listInvoices:
            let clientID = try args.uuid("client_id")
            let month = try args.contains("month") ? args.month() : nil
            let invoices = billing.invoices.filter {
                (clientID == nil || $0.draft.client.id == clientID) && (month == nil || $0.draft.month == month)
            }.sorted { $0.sequence > $1.sequence }
            return try args.page(invoices, key: "invoices") { ToolOutput.invoice($0, includeDraft: false) }
        case .getInvoice:
            let number = try args.requiredText("number").uppercased()
            guard let invoice = billing.invoices.first(where: { $0.number == number }) else {
                throw ToolFailure.notFound("Invoice")
            }
            return ["invoice": ToolOutput.invoice(invoice, includeDraft: true)]
        default:
            throw ToolFailure(code: "internal_error", message: "The tool is unavailable.")
        }
    }

    private func write(_ tool: ToolName, _ args: ToolArguments, data: inout TrackingData) throws -> Value {
        switch tool {
        case .startTimer:
            let timer: TimeEntry
            if let sourceID = try args.uuid("copy_entry_id") {
                guard !args.contains("description"), !args.contains("project_id") else {
                    throw ToolFailure.invalid("Supply either 'copy_entry_id' or a description and optional project.")
                }
                let source = try completedEntry(sourceID, in: data)
                timer = try data.startTimer(description: source.description, projectID: nil, copying: source)
            } else {
                let projectID = try projectAssignment(args, current: nil, in: data)
                timer = try data.startTimer(description: args.requiredText("description"), projectID: projectID)
            }
            return ["timer": try ToolOutput.entry(timer)]
        case .stopTimer:
            return ["entry": try ToolOutput.entry(data.stopTimer(id: args.requiredID()))]
        case .createEntry:
            let projectID = try projectAssignment(args, current: nil, in: data)
            let entry = try data.recordEntry(description: args.requiredText("description"), projectID: projectID,
                                             billable: args.bool("billable"), start: args.requiredTimestamp("start"),
                                             end: args.requiredTimestamp("end"))
            return ["entry": try ToolOutput.entry(entry)]
        case .updateEntry:
            let current = try completedEntry(args.requiredID(), in: data)
            try requireRevision(args, matching: current)
            let projectID = try projectAssignment(args, current: current.projectID, in: data)
            guard let currentEnd = current.timeInterval.end else { throw TrackingError.entryChanged }
            let entry = try data.editEntry(current, description: args.text("description") ?? current.description,
                                           projectID: projectID, billable: args.bool("billable") ?? current.billable,
                                           start: args.timestamp("start") ?? current.timeInterval.start,
                                           end: args.timestamp("end") ?? currentEnd)
            return ["entry": try ToolOutput.entry(entry)]
        case .deleteEntry:
            let entry = try completedEntry(args.requiredID(), in: data)
            try requireRevision(args, matching: entry)
            try data.removeEntry(entry)
            return ["deleted_id": ToolOutput.uuid(entry.id)]
        case .createProject:
            let project = try data.addProject(name: args.requiredText("name"), billable: args.bool("billable") ?? false,
                                              clientID: args.uuid("client_id", nullable: true), color: args.color())
            return ["project": try ToolOutput.project(project)]
        case .updateProject:
            let id = try args.requiredID()
            guard let current = data.projects.first(where: { $0.id == id }) else {
                throw ToolFailure.notFound("Project")
            }
            try requireRevision(args, matching: current)
            let clientID = try args.contains("client_id") ? args.uuid("client_id", nullable: true) : current.clientID
            let color = try args.contains("color") ? args.color() : current.color
            let project = try data.editProject(current, name: args.text("name") ?? current.name,
                                               billable: args.bool("billable") ?? current.billable,
                                               clientID: clientID, color: color)
            return ["project": try ToolOutput.project(project)]
        case .createClient:
            let client = try BillingClient(contact: BillingContact(name: args.requiredText("name"),
                                                                   details: args.text("details") ?? ""),
                                           hourlyRate: args.rate(), currency: args.requiredText("currency"))
            try data.saveClient(client, replacing: nil)
            return ["client": try ToolOutput.client(client)]
        case .updateClient:
            let id = try args.requiredID()
            guard let current = data.billing?.clients.first(where: { $0.id == id }) else {
                throw ToolFailure.notFound("Billing client")
            }
            try requireRevision(args, matching: current)
            let contact = try BillingContact(name: args.text("name") ?? current.contact.name,
                                             details: args.text("details") ?? current.contact.details)
            let rate = try args.contains("hourly_rate") ? args.rate() : current.hourlyRate
            let client = try BillingClient(id: id, contact: contact, hourlyRate: rate,
                                           currency: args.text("currency") ?? current.currency)
            try data.saveClient(client, replacing: current)
            return ["client": try ToolOutput.client(client)]
        case .updateIssuer:
            let current = data.billing?.issuer ?? BillingContact()
            try requireRevision(args, matching: current)
            let issuer = try BillingContact(name: args.text("name") ?? current.name,
                                            details: args.text("details") ?? current.details)
            try data.saveIssuer(issuer, replacing: current)
            return ["issuer": try ToolOutput.issuer(issuer)]
        case .issueInvoice:
            let (draft, calendar) = try invoiceDraft(args, data: data)
            let revision = try ToolOutput.revision(draft, context: calendar.timeZone.identifier)
            guard try args.requiredText("revision") == revision else { throw BillingError.draftChanged }
            guard !draft.issuer.name.isEmpty, !draft.entryIDs.isEmpty else {
                throw ToolFailure(code: "invoice_not_ready", message: "Add issuer details and billable time before issuing.")
            }
            let invoice = try data.issueInvoice(draft, calendar: calendar)
            return ["invoice": ToolOutput.invoice(invoice, includeDraft: true)]
        default:
            throw ToolFailure(code: "internal_error", message: "The tool is unavailable.")
        }
    }

    private func report(_ args: ToolArguments, data: TrackingData) throws -> Value {
        let periodName = try args.requiredText("period")
        let period: TimeReport.Period
        switch periodName {
        case "week": period = .week
        case "month": period = .month
        default: throw ToolFailure.invalid("'period' must be 'week' or 'month'.")
        }
        let zone = try args.timeZone()
        var calendar = Calendar.current
        calendar.timeZone = zone
        let date = try args.localDate(in: zone)
        let report = try TimeReport(entries: filteredEntries(args, in: data),
                                    period: period, containing: date, calendar: calendar)
        let formatter = localDateFormatter(in: zone)
        let days: [Value] = report.days.map {
            ["date": .string(formatter.string(from: $0.date)), "duration_seconds": .double($0.duration),
             "session_count": .int($0.sessions.count)]
        }
        return ["period": .string(periodName), "time_zone": .string(zone.identifier),
                "total_seconds": .double(report.totalDuration), "days": .array(days)]
    }

    private func filteredEntries(_ args: ToolArguments, in data: TrackingData) throws -> [TimeEntry] {
        let projectID = try args.uuid("project_id", nullable: true)
        let filterProject = args.contains("project_id")
        let billable = try args.bool("billable")
        return data.entries.filter {
            !$0.isRunning && (!filterProject || $0.projectID == projectID) && (billable == nil || $0.billable == billable)
        }
    }

    private func projectAssignment(_ args: ToolArguments, current: UUID?, in data: TrackingData) throws -> UUID? {
        guard args.contains("project_id") else { return current }
        let id = try args.uuid("project_id", nullable: true)
        if let id, !data.projects.contains(where: { $0.id == id }) { throw ToolFailure.notFound("Project") }
        return id
    }

    private func entry(_ id: UUID, in data: TrackingData) throws -> TimeEntry {
        guard let entry = data.entries.first(where: { $0.id == id }) else { throw ToolFailure.notFound("Entry") }
        return entry
    }

    private func completedEntry(_ id: UUID, in data: TrackingData) throws -> TimeEntry {
        let entry = try entry(id, in: data)
        guard !entry.isRunning else {
            throw ToolFailure(code: "entry_running", message: "Stop this timer before using it as a completed entry.")
        }
        return entry
    }

    private func requireRevision<T: Encodable>(_ args: ToolArguments, matching value: T) throws {
        guard try args.requiredText("revision") == ToolOutput.revision(value) else { throw ToolFailure.conflict }
    }

    private func invoiceDraft(_ args: ToolArguments, data: TrackingData) throws -> (InvoiceDraft, Calendar) {
        let id = try args.requiredID("client_id")
        let month = try args.month()
        let billing = data.billing ?? BillingData()
        guard billing.clients.contains(where: { $0.id == id }) else { throw ToolFailure.notFound("Billing client") }
        if let invoice = billing.invoice(clientID: id, month: month) {
            throw ToolFailure(code: "invoice_already_issued", message: "Invoice \(invoice.number) has already been issued for this client and month.")
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try args.timeZone()
        guard let draft = billing.draft(clientID: id, month: month, calendar: calendar,
                                        projects: data.projects, entries: data.entries) else {
            throw ToolFailure(code: "hourly_invoicing_disabled", message: "This client has no hourly rate.")
        }
        return (draft, calendar)
    }

    private func result(_ value: Value) throws -> CallTool.Result {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let text = String(decoding: try encoder.encode(value), as: UTF8.self)
        return CallTool.Result(content: [.text(text: text, annotations: nil, _meta: nil)], structuredContent: Optional.some(value))
    }

    private static func failure(for error: Error) -> ToolFailure {
        if let failure = error as? ToolFailure { return failure }
        if let error = error as? TrackingError {
            let code: String
            switch error {
            case .timerAlreadyRunning: code = "timer_already_running"
            case .timerAlreadyStopped: code = "timer_already_stopped"
            case .entryChanged, .projectChanged: code = "conflict"
            default: code = "invalid_arguments"
            }
            return ToolFailure(code: code, message: error.localizedDescription)
        }
        if let error = error as? BillingError {
            let code: String
            switch error {
            case .clientChanged, .issuerChanged: code = "conflict"
            case .draftChanged: code = "draft_changed"
            case .invoiceAlreadyIssued: code = "invoice_already_issued"
            case .invalidDetails: code = "invalid_arguments"
            }
            return ToolFailure(code: code, message: error.localizedDescription)
        }
        return ToolFailure(code: "store_error", message: "Could not read or save the local tracking data.")
    }
}
