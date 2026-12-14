import Foundation
import MCP
import TimeTrackerCore

struct ToolFailure: LocalizedError {
    let code: String
    let message: String

    var errorDescription: String? { message }

    static func invalid(_ message: String) -> Self {
        Self(code: "invalid_arguments", message: message)
    }

    static func notFound(_ record: String) -> Self {
        Self(code: "not_found", message: "\(record) was not found.")
    }

    static let conflict = Self(code: "conflict", message: "This record changed. Read the latest version and try again.")
}

struct ToolArguments {
    let values: [String: Value]

    init(_ values: [String: Value], tool: ToolName) throws {
        let properties = tool.definition.inputSchema.objectValue?["properties"]?.objectValue ?? [:]
        if let key = values.keys.sorted().first(where: { properties[$0] == nil }) {
            throw ToolFailure.invalid("Unknown argument '\(key)'.")
        }
        self.values = values
    }

    func contains(_ key: String) -> Bool { values[key] != nil }

    func text(_ key: String, nullable: Bool = false) throws -> String? {
        guard let value = values[key], !(nullable && value.isNull) else { return nil }
        guard let result = value.stringValue else { throw ToolFailure.invalid("'\(key)' must be a string.") }
        return result
    }

    func requiredText(_ key: String) throws -> String {
        guard let value = try text(key) else { throw ToolFailure.invalid("'\(key)' is required.") }
        return value
    }

    func uuid(_ key: String, nullable: Bool = false) throws -> UUID? {
        guard let raw = try text(key, nullable: nullable) else { return nil }
        guard let id = UUID(uuidString: raw) else { throw ToolFailure.invalid("'\(key)' must be a UUID.") }
        return id
    }

    func requiredID(_ key: String = "id") throws -> UUID {
        guard let value = try uuid(key) else { throw ToolFailure.invalid("'\(key)' is required.") }
        return value
    }

    func bool(_ key: String) throws -> Bool? {
        guard let value = values[key] else { return nil }
        guard let result = value.boolValue else { throw ToolFailure.invalid("'\(key)' must be a boolean.") }
        return result
    }

    func integer(_ key: String, range: ClosedRange<Int>, fallback: Int) throws -> Int {
        guard let value = values[key] else { return fallback }
        guard let number = value.intValue, range.contains(number) else {
            throw ToolFailure.invalid("'\(key)' must be an integer from \(range.lowerBound) to \(range.upperBound).")
        }
        return number
    }

    func timestamp(_ key: String) throws -> Date? {
        guard let text = try text(key) else { return nil }
        let pattern = #"^[0-9]{4}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](\.[0-9]+)?(Z|[+-]([01][0-9]|2[0-3]):[0-5][0-9])$"#
        guard text.range(of: pattern, options: .regularExpression) != nil,
              parseLocalDate(String(text.prefix(10)), in: .gmt) != nil,
              let date = timestampFormatter().date(from: text) ?? timestampFormatter(fractional: false).date(from: text) else {
            throw ToolFailure.invalid("'\(key)' must be an RFC 3339 timestamp with an explicit UTC offset.")
        }
        return date
    }

    func requiredTimestamp(_ key: String) throws -> Date {
        guard let value = try timestamp(key) else { throw ToolFailure.invalid("'\(key)' is required.") }
        return value
    }

    func month() throws -> BillingMonth {
        let raw = try requiredText("month")
        guard raw.range(of: #"^[0-9]{4}-[0-9]{2}$"#, options: .regularExpression) != nil,
              let year = Int(raw.prefix(4)), let month = Int(raw.suffix(2)),
              let value = BillingMonth(year: year, month: month) else {
            throw ToolFailure.invalid("'month' must be a calendar month in YYYY-MM format.")
        }
        return value
    }

    func timeZone() throws -> TimeZone {
        guard let raw = try text("time_zone") else { return .current }
        guard let zone = TimeZone(identifier: raw) else {
            throw ToolFailure.invalid("'time_zone' must be a valid time zone identifier.")
        }
        return zone
    }

    func localDate(in timeZone: TimeZone) throws -> Date {
        let raw = try requiredText("date")
        guard raw.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else {
            throw ToolFailure.invalid("'date' must be a local date in YYYY-MM-DD format.")
        }
        guard let date = parseLocalDate(raw, in: timeZone) else {
            throw ToolFailure.invalid("'date' must be a valid local calendar date.")
        }
        return date
    }

    func color() throws -> ProjectColor? {
        guard let raw = try text("color", nullable: true) else { return nil }
        guard let color = ProjectColor(rawValue: raw) else {
            throw ToolFailure.invalid("'color' must be one of the project colors.")
        }
        return color
    }

    func rate() throws -> Decimal? {
        guard let raw = try text("hourly_rate", nullable: true) else { return nil }
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard raw.utf8.count <= 39, parts.joined().count <= 38,
              raw.range(of: ToolName.ratePattern, options: .regularExpression) != nil,
              let value = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")), value > 0 else {
            throw ToolFailure.invalid("'hourly_rate' must be a positive decimal string with up to 38 digits, or null.")
        }
        return value
    }

    func page<T>(_ records: [T], key: String, encode: (T) throws -> Value) throws -> Value {
        let limit = try integer("limit", range: 1...100, fallback: 50)
        let offset = try integer("offset", range: 0...Int.max, fallback: 0)
        let slice = records.dropFirst(min(offset, records.count)).prefix(limit)
        let end = slice.endIndex
        return [key: .array(try slice.map(encode)), "total": .int(records.count),
                "next_offset": end < records.count ? .int(end) : .null]
    }
}

func timestampFormatter(fractional: Bool = true) -> ISO8601DateFormatter {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = fractional ? [.withInternetDateTime, .withFractionalSeconds] : .withInternetDateTime
    return formatter
}

func localDateFormatter(in zone: TimeZone) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = zone
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
}

private func parseLocalDate(_ raw: String, in zone: TimeZone) -> Date? {
    let formatter = localDateFormatter(in: zone)
    guard let date = formatter.date(from: raw), formatter.string(from: date) == raw else { return nil }
    return date
}
