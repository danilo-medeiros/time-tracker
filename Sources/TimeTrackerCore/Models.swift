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

    public var normalizedDescription: String { Self.normalize(description) }

    public static func recent(_ entries: [TimeEntry], limit: Int = 10) -> [TimeEntry] {
        var seen = Set<EntryIdentity>()
        return Array(entries.filter { !$0.isRunning }.sorted {
            $0.timeInterval.start > $1.timeInterval.start
        }.filter { seen.insert(EntryIdentity($0)).inserted }.prefix(limit))
    }

    /// Completed entries of one project whose names match `query`, one per name: those that start with it first,
    /// then those with a word that starts with it, then the rest; most recent first within each group.
    public static func suggestions(matching query: String, projectID: UUID?, in entries: [TimeEntry],
                                   limit: Int = 6) -> [TimeEntry] {
        let needle = normalize(query)
        guard !needle.isEmpty else { return [] }
        var seen = Set<String>()
        let candidates = entries.filter { !$0.isRunning && $0.projectID == projectID }
            .sorted { $0.timeInterval.start > $1.timeInterval.start }
            .filter { seen.insert($0.normalizedDescription).inserted }
        let ranked = candidates.compactMap { entry -> (rank: Int, entry: TimeEntry)? in
            let name = entry.normalizedDescription
            guard name != needle, let range = name.range(of: needle) else { return nil }
            if range.lowerBound == name.startIndex { return (0, entry) }
            if name.contains(" " + needle) { return (1, entry) }
            return (2, entry)
        }
        // A stable sort keeps the recency order inside each rank.
        return Array(ranked.enumerated().sorted {
            ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset)
        }.prefix(limit).map(\.element.entry))
    }

    private static func normalize(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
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
