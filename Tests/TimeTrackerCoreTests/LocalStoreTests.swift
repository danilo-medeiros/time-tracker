import Foundation
import XCTest
@testable import TimeTrackerCore

final class LocalStoreTests: XCTestCase {
    func testRenamedAppUsesExistingLocalStore() throws {
        let support = temporaryFile().deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: support) }
        let previousFile = support
            .appendingPathComponent("Clockify Bar", isDirectory: true)
            .appendingPathComponent("tracking.json")
        let previousStore = LocalStore(fileURL: previousFile)
        let running = TimeEntry(description: "Design", projectID: nil, billable: false, start: Date())
        _ = try previousStore.update { $0.entries.append(running) }

        let store = LocalStore(applicationSupportDirectory: support)
        XCTAssertEqual(try store.load().running?.id, running.id)
        let project = Project(name: "Website", billable: true)
        _ = try store.update { $0.projects.append(project) }
        XCTAssertEqual(try previousStore.load().projects.first?.id, project.id)
    }

    func testFreshInstallWritesToTimeTrackerDirectory() throws {
        let support = temporaryFile().deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: support) }
        let store = LocalStore(applicationSupportDirectory: support)
        let project = Project(name: "Website", billable: true)
        _ = try store.update { $0.projects.append(project) }

        let file = support
            .appendingPathComponent("Time Tracker", isDirectory: true)
            .appendingPathComponent("tracking.json")
        XCTAssertEqual(try LocalStore(fileURL: file).load().projects.first?.id, project.id)
    }

    func testMissingStoreStartsEmptyAndSavesAllEntries() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = LocalStore(fileURL: file)
        XCTAssertTrue(try store.load().entries.isEmpty)
        XCTAssertNil(try store.loadIfPresent())

        let now = Date()
        let project = Project(name: "Website", billable: true)
        _ = try store.update { data in
            data.projects.append(project)
            for index in 0..<55 {
                var entry = TimeEntry(description: "Activity \(index)", projectID: project.id,
                                      billable: project.billable, start: now.addingTimeInterval(Double(index)))
                entry.timeInterval.end = entry.timeInterval.start.addingTimeInterval(60)
                data.entries.append(entry)
            }
        }

        let restored = try LocalStore(fileURL: file).load()
        XCTAssertEqual(restored.projects.first?.id, project.id)
        XCTAssertEqual(restored.entries.count, 55)
        XCTAssertEqual(restored.entries.last?.projectID, project.id)
        _ = try store.update { $0.entries.removeAll() }
        XCTAssertEqual(try store.loadIfPresent()?.entries, [])
        XCTAssertEqual(TimeEntry.recent(restored.entries).count, 10)
        XCTAssertEqual(TimeEntry.recent(restored.entries).first?.description, "Activity 54")
    }

    func testCorruptStoreIsPreserved() throws {
        let file = temporaryFile()
        let directory = file.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let original = Data("invalid JSON".utf8)
        try original.write(to: file)
        let store = LocalStore(fileURL: file)

        XCTAssertThrowsError(try store.load())
        XCTAssertThrowsError(try store.update { $0.projects.append(Project(name: "Website", billable: false)) })
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("tracking.json")
    }
}
