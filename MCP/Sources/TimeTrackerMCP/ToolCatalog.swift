import MCP
import TimeTrackerCore

enum ToolName: String, CaseIterable {
    case getRunningTimer = "get_running_timer"
    case listEntries = "list_entries"
    case getEntry = "get_entry"
    case listRecentActivities = "list_recent_activities"
    case listProjects = "list_projects"
    case getTimeReport = "get_time_report"
    case listClients = "list_billing_clients"
    case getIssuer = "get_billing_issuer"
    case previewInvoice = "preview_invoice"
    case listInvoices = "list_invoices"
    case getInvoice = "get_invoice"
    case startTimer = "start_timer"
    case stopTimer = "stop_timer"
    case createEntry = "create_completed_entry"
    case updateEntry = "update_entry"
    case deleteEntry = "delete_entry"
    case createProject = "create_project"
    case updateProject = "update_project"
    case createClient = "create_billing_client"
    case updateClient = "update_billing_client"
    case updateIssuer = "update_billing_issuer"
    case issueInvoice = "issue_invoice"

    var definition: Tool {
        let id = string("Record UUID.", format: "uuid")
        let revision = string("Revision from a fresh read of this record.")
        let projectID = nullable(string("Project UUID. Null clears the project.", format: "uuid"))
        let projectFilter = nullable(string("Project UUID. Null selects unassigned sessions.", format: "uuid"))
        let clientID = string("Billing client UUID.", format: "uuid")
        let assignedClient = nullable(string("Billing client UUID. Null clears the assignment.", format: "uuid"))
        let description: Value = ["type": "string", "maxLength": 3000]
        let date = string("RFC 3339 timestamp with an explicit UTC offset.", format: "date-time")
        let zone = string("IANA time zone, such as Europe/Lisbon. Defaults to the Mac’s current time zone.")
        let month: Value = ["type": "string", "pattern": "^[0-9]{4}-(0[1-9]|1[0-2])$",
                            "description": "Calendar month in YYYY-MM format."]
        let page: [String: Value] = ["limit": integer(1, through: 100, defaultingTo: 50),
                                     "offset": ["type": "integer", "minimum": 0, "default": 0]]
        let project: [String: Value] = [
            "name": string("Project name."), "billable": ["type": "boolean"],
            "client_id": assignedClient,
            "color": nullable(["type": "string", "enum": .array(ProjectColor.allCases.map { .string($0.rawValue) })])
        ]
        let entry: [String: Value] = [
            "description": description, "project_id": projectID, "billable": ["type": "boolean"],
            "start": date, "end": date
        ]
        let contact: [String: Value] = ["name": string("Billing contact name."), "details": string("Billing contact details.")]
        let client = contact.merging([
            "currency": ["type": "string", "pattern": "^[A-Z]{3}$", "description": "ISO 4217 currency code."],
            "hourly_rate": nullable(["type": "string", "pattern": .string(Self.ratePattern),
                                     "description": "Positive decimal string. Null disables hourly invoicing."])
        ]) { _, value in value }
        let invoicePeriod = ["client_id": clientID, "month": month, "time_zone": zone]
        switch self {
        case .getRunningTimer:
            return tool("Get the current timer and elapsed seconds. The timer is null when idle.")
        case .listEntries:
            return tool("List completed sessions newest first. Date bounds select sessions overlapping [from, to).",
                        page.merging(["from": date, "to": date, "project_id": projectFilter,
                                      "billable": ["type": "boolean"], "query": string("Activity description substring.")])
                        { _, value in value })
        case .getEntry:
            return tool("Get a session by UUID, including its revision.", ["id": id], required: ["id"])
        case .listRecentActivities:
            return tool("List distinct recent completed activities that can be copied into a new timer.",
                        ["limit": integer(1, through: 100, defaultingTo: 10)])
        case .listProjects:
            return tool("List projects and their revisions, billing defaults, client assignments, and colors.")
        case .getTimeReport:
            return tool("Get completed time by local day for the week or month containing the given date.",
                        ["period": ["type": "string", "enum": ["week", "month"]],
                         "date": string("Local date in YYYY-MM-DD format.", format: "date"),
                         "time_zone": zone, "project_id": projectFilter, "billable": ["type": "boolean"]],
                        required: ["period", "date"])
        case .listClients:
            return tool("List billing clients, their hourly rates, currencies, and revisions.")
        case .getIssuer:
            return tool("Get the business details and revision used for issuing invoices.")
        case .previewInvoice:
            return tool("Preview a monthly hourly invoice. Returns the draft revision used to issue it.",
                        invoicePeriod, required: ["client_id", "month"])
        case .listInvoices:
            return tool("List issued invoice summaries newest first.",
                        page.merging(["client_id": clientID, "month": month]) { _, value in value })
        case .getInvoice:
            return tool("Get an issued invoice and its saved line items by invoice number.",
                        ["number": string("Issued invoice number, such as INV-0001.")], required: ["number"])
        case .startTimer:
            return tool("Start the only active timer. Supply a description and optional project, or copy a completed entry.",
                        ["description": description, "project_id": projectID, "copy_entry_id": id],
                        effect: .add, alternatives: [
                            ["required": ["description"], "not": ["required": ["copy_entry_id"]]],
                            ["required": ["copy_entry_id"],
                             "not": ["anyOf": [["required": ["description"]], ["required": ["project_id"]]]]]
                        ])
        case .stopTimer:
            return tool("Stop the active timer with the given session ID. Calendar sync can mirror the completed session.",
                        ["id": id], required: ["id"], effect: .calendarChange)
        case .createEntry:
            return tool("Backfill a completed session. An omitted billable value uses the project default.",
                        entry, required: ["description", "start", "end"], effect: .calendarAdd)
        case .updateEntry:
            return tool("Patch a completed session. Omitted fields keep their values. Calendar sync can update its event.",
                        entry.merging(["id": id, "revision": revision]) { _, value in value },
                        required: ["id", "revision"], effect: .calendarChange)
        case .deleteEntry:
            return tool("Delete a completed session and its mirrored Calendar event when sync is enabled.",
                        ["id": id, "revision": revision], required: ["id", "revision"], effect: .calendarChange)
        case .createProject:
            return tool("Create a project with an optional default billable setting, client, and color.",
                        project, required: ["name"], effect: .add)
        case .updateProject:
            return tool("Patch a project. Omitted fields keep their values. Billing defaults apply to new sessions.",
                        project.merging(["id": id, "revision": revision]) { _, value in value },
                        required: ["id", "revision"], effect: .calendarChange)
        case .createClient:
            return tool("Create a billing client. An omitted hourly rate disables hourly invoicing.",
                        client, required: ["name", "currency"], effect: .add)
        case .updateClient:
            return tool("Patch billing client details. Omitted fields keep their values.",
                        client.merging(["id": id, "revision": revision]) { _, value in value },
                        required: ["id", "revision"], effect: .change)
        case .updateIssuer:
            return tool("Patch the business details for future invoices. Omitted fields keep their values.",
                        contact.merging(["revision": revision]) { _, value in value },
                        required: ["revision"], effect: .change)
        case .issueInvoice:
            return tool("Issue a reviewed preview locally. Supply its revision and time zone. This saves an invoice number.",
                        invoicePeriod.merging(["revision": revision]) { _, value in value },
                        required: ["client_id", "month", "revision"], effect: .add)
        }
    }

    static let ratePattern = "^[0-9]+(\\.[0-9]+)?$"

    private enum Effect {
        case read, add, change, calendarAdd, calendarChange
    }

    private func tool(_ description: String, _ properties: [String: Value] = [:],
                      required: [String] = [], effect: Effect = .read, alternatives: [Value] = []) -> Tool {
        var schema: [String: Value] = ["type": "object", "properties": .object(properties),
                                       "additionalProperties": false]
        if !required.isEmpty { schema["required"] = .array(required.map(Value.string)) }
        if !alternatives.isEmpty { schema["oneOf"] = .array(alternatives) }
        return Tool(name: rawValue, description: description, inputSchema: .object(schema),
                    annotations: .init(readOnlyHint: effect == .read,
                                       destructiveHint: effect == .read ? nil : effect == .change || effect == .calendarChange,
                                       openWorldHint: effect == .calendarAdd || effect == .calendarChange))
    }

    private func string(_ description: String, format: String? = nil) -> Value {
        var schema: [String: Value] = ["type": "string", "description": .string(description)]
        if let format { schema["format"] = .string(format) }
        return .object(schema)
    }

    private func nullable(_ schema: Value) -> Value {
        ["anyOf": [schema, ["type": "null"]]]
    }

    private func integer(_ minimum: Int, through maximum: Int, defaultingTo fallback: Int) -> Value {
        ["type": "integer", "minimum": .int(minimum), "maximum": .int(maximum), "default": .int(fallback)]
    }
}
