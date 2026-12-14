import Darwin
import Foundation
import MCP
import TimeTrackerCore

let arguments = Array(CommandLine.arguments.dropFirst())
let usage = "Usage: TimeTrackerMCP [--store /absolute/path/to/tracking.json]\n"

if arguments == ["--help"] || arguments == ["-h"] {
    print(usage, terminator: "")
    exit(EXIT_SUCCESS)
}

let store: LocalStore
switch arguments {
case []:
    store = LocalStore()
case let values where values.count == 2 && values[0] == "--store" && values[1].hasPrefix("/"):
    store = LocalStore(fileURL: URL(fileURLWithPath: values[1]).standardizedFileURL)
default:
    FileHandle.standardError.write(Data(usage.utf8))
    exit(EXIT_FAILURE)
}

let tools = TimeTrackerTools(store: store)
let server = Server(name: "time-tracker", version: "1.0.0", title: "Time Tracker",
                    instructions: "Use stable record IDs for writes. Read a fresh revision before patching or deleting a record. Preview a monthly invoice before issuing it.",
                    capabilities: .init(tools: .init()))
await server.withMethodHandler(ListTools.self) { _ in
    ListTools.Result(tools: ToolName.allCases.map(\.definition))
}
await server.withMethodHandler(CallTool.self) { tools.call($0) }
try await server.start(transport: StdioTransport())
await server.waitUntilCompleted()
