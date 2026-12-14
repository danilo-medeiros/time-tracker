import CryptoKit
import Foundation
import MCP
import TimeTrackerCore

enum ToolOutput {
    static func entry(_ entry: TimeEntry) throws -> Value {
        let formatter = timestampFormatter()
        let interval = entry.timeInterval
        return ["id": uuid(entry.id), "description": .string(entry.description),
                "project_id": uuid(entry.projectID), "billable": .bool(entry.billable),
                "start": .string(formatter.string(from: interval.start)),
                "end": interval.end.map { .string(formatter.string(from: $0)) } ?? .null,
                "duration_seconds": interval.end.map { .double($0.timeIntervalSince(interval.start)) } ?? .null,
                "revision": .string(try revision(entry))]
    }

    static func project(_ project: Project) throws -> Value {
        ["id": uuid(project.id), "name": .string(project.name), "billable": .bool(project.billable),
         "client_id": uuid(project.clientID), "color": project.color.map { .string($0.rawValue) } ?? .null,
         "revision": .string(try revision(project))]
    }

    static func client(_ client: BillingClient) throws -> Value {
        var fields = clientFields(client)
        fields["revision"] = .string(try revision(client))
        return .object(fields)
    }

    static func issuer(_ issuer: BillingContact) throws -> Value {
        ["name": .string(issuer.name), "details": .string(issuer.details),
         "revision": .string(try revision(issuer))]
    }

    static func draft(_ draft: InvoiceDraft) -> Value {
        let sections: [Value] = draft.sections.map { section in
            let lines: [Value] = section.lines.map {
                ["task": .string($0.task), "seconds": .double($0.seconds), "amount": money($0.amount)]
            }
            return ["project_id": uuid(section.id), "project": .string(section.project), "lines": .array(lines)]
        }
        return ["client": .object(clientFields(draft.client)),
                "issuer": ["name": .string(draft.issuer.name), "details": .string(draft.issuer.details)],
                "month": month(draft.month), "hourly_rate": money(draft.hourlyRate),
                "currency": .string(draft.client.currency), "sections": .array(sections),
                "entry_ids": .array(draft.entryIDs.map { uuid($0) }),
                "total_seconds": .double(draft.totalSeconds), "total_amount": money(draft.totalAmount)]
    }

    static func invoice(_ invoice: IssuedInvoice, includeDraft: Bool) -> Value {
        var fields: [String: Value] = [
            "number": .string(invoice.number), "issued_at": .string(timestampFormatter().string(from: invoice.issuedAt)),
            "time_zone": .string(invoice.timeZoneIdentifier), "month": month(invoice.draft.month),
            "client_id": uuid(invoice.draft.client.id), "client_name": .string(invoice.draft.client.contact.name),
            "total_seconds": .double(invoice.draft.totalSeconds), "total_amount": money(invoice.draft.totalAmount),
            "currency": .string(invoice.draft.client.currency)
        ]
        if includeDraft { fields["draft"] = draft(invoice.draft) }
        return .object(fields)
    }

    static func revision<T: Encodable>(_ value: T, context: String = "") throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var hash = SHA256()
        hash.update(data: Data(context.utf8))
        hash.update(data: try encoder.encode(value))
        return Data(hash.finalize()).base64EncodedString()
    }

    static func uuid(_ value: UUID?) -> Value {
        value.map { .string($0.uuidString) } ?? .null
    }

    private static func month(_ value: BillingMonth) -> Value {
        .string(String(format: "%04d-%02d", value.year, value.month))
    }

    private static func money(_ value: Decimal) -> Value {
        .string(NSDecimalNumber(decimal: value).stringValue)
    }

    private static func clientFields(_ client: BillingClient) -> [String: Value] {
        ["id": uuid(client.id), "name": .string(client.contact.name), "details": .string(client.contact.details),
         "currency": .string(client.currency), "hourly_rate": client.hourlyRate.map(money) ?? .null]
    }
}
