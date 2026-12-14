import Foundation

public enum ProjectColor: String, Codable, CaseIterable {
    case blue, purple, teal, orange, pink, indigo, green, red
}

public struct Project: Codable, Identifiable, Equatable {
    public let id: UUID
    public var name: String
    public var billable: Bool
    public var clientID: UUID?
    public var color: ProjectColor?

    public init(name: String, billable: Bool, clientID: UUID? = nil, color: ProjectColor? = nil) {
        id = UUID()
        self.name = name
        self.billable = billable
        self.clientID = clientID
        self.color = color
    }
}

public struct TimeEntry: Codable, Identifiable, Equatable {
    public struct Interval: Codable, Equatable {
        public var start: Date
        public var end: Date?
    }

    public let id: UUID
    public var description: String
    public var projectID: UUID?
    public var billable: Bool
    public var timeInterval: Interval

    public init(description: String, projectID: UUID?, billable: Bool, start: Date) {
        id = UUID()
        self.description = description
        self.projectID = projectID
        self.billable = billable
        timeInterval = Interval(start: start, end: nil)
    }

    public var title: String {
        description.isEmpty ? "Untitled entry" : description
    }

    public var isRunning: Bool { timeInterval.end == nil }

    public var normalizedDescription: String {
        description.split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    public static func recent(_ entries: [TimeEntry], limit: Int = 10) -> [TimeEntry] {
        var seen = Set<EntryIdentity>()
        return Array(entries.filter { !$0.isRunning }.sorted {
            $0.timeInterval.start > $1.timeInterval.start
        }.filter { seen.insert(EntryIdentity($0)).inserted }.prefix(limit))
    }

    private struct EntryIdentity: Hashable {
        let description: String
        let projectID: UUID?
        let billable: Bool

        init(_ entry: TimeEntry) {
            description = entry.description
            projectID = entry.projectID
            billable = entry.billable
        }
    }
}
