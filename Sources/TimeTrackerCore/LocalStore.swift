import Darwin
import Foundation

public struct TrackingData: Codable, Equatable {
    public var projects: [Project] = []
    public var entries: [TimeEntry] = []
    public var billing: BillingData?

    public init() {}

    public var running: TimeEntry? { entries.first(where: \.isRunning) }
}

public struct LocalStore: Sendable {
    public struct FileVersion: Equatable {
        fileprivate let inode: UInt64
        fileprivate let modifiedAt: Date?
    }

    private let fileURL: URL

    public init() {
        self.init(applicationSupportDirectory: .applicationSupportDirectory)
    }

    init(applicationSupportDirectory: URL) {
        let currentFile = applicationSupportDirectory
            .appendingPathComponent("Time Tracker", isDirectory: true)
            .appendingPathComponent("tracking.json")
        let previousFile = applicationSupportDirectory
            .appendingPathComponent("Clockify Bar", isDirectory: true)
            .appendingPathComponent("tracking.json")
        let files = FileManager.default
        // Keep existing installations on the same store, including its lock file.
        if !files.fileExists(atPath: currentFile.path), files.fileExists(atPath: previousFile.path) {
            self.init(fileURL: previousFile)
        } else {
            self.init(fileURL: currentFile)
        }
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public var directoryURL: URL { fileURL.deletingLastPathComponent() }

    public func fileVersion() throws -> FileVersion? {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
            return FileVersion(inode: attributes[.systemFileNumber] as? UInt64 ?? 0,
                               modifiedAt: attributes[.modificationDate] as? Date)
        } catch let error as CocoaError
            where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    public func load() throws -> TrackingData {
        try loadIfPresent() ?? TrackingData()
    }

    public func loadIfPresent() throws -> TrackingData? {
        try Self.withLock(LOCK_SH, for: fileURL, perform: read)
    }

    public func update(_ change: (inout TrackingData) throws -> Void) throws -> TrackingData {
        try transaction { data in
            try change(&data)
            return data
        }
    }

    public func transaction<Result>(_ change: (inout TrackingData) throws -> Result) throws -> Result {
        try Self.withExclusiveLock(for: fileURL) {
            var data = try read() ?? TrackingData()
            let result = try change(&data)
            try JSONEncoder().encode(data).write(to: fileURL, options: .atomic)
            return result
        }
    }

    private func read() throws -> TrackingData? {
        do {
            return try JSONDecoder().decode(TrackingData.self, from: Data(contentsOf: fileURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    public static func withExclusiveLock<T>(for fileURL: URL, perform action: () throws -> T) throws -> T {
        try withLock(LOCK_EX, for: fileURL, perform: action)
    }

    private static func withLock<T>(
        _ operation: Int32, for fileURL: URL, perform action: () throws -> T
    ) throws -> T {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Lock a separate file because an atomic write replaces the data file.
        let lockURL = fileURL.appendingPathExtension("lock")
        let descriptor = open(lockURL.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { close(descriptor) }
        while flock(descriptor, operation) == -1 {
            let code = errno
            guard code == EINTR else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
        }
        return try action()
    }
}
