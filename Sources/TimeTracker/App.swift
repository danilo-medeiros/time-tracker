import SwiftUI
import TimeTrackerCore

@main
@MainActor
struct TimeTrackerApp: App {
    @StateObject private var model: TrackerModel
    @StateObject private var calendarSync: CalendarSyncModel

    init() {
        let store = LocalStore()
        let sync = CalendarSyncModel(localStore: store)
        _calendarSync = StateObject(wrappedValue: sync)
        _model = StateObject(wrappedValue: TrackerModel(store: store, onDataChange: sync.requestSync))
    }

    var body: some Scene {
        Window("Time Tracker", id: "tracker") {
            TrackerView(model: model)
                .frame(minWidth: 720, minHeight: 460)
                .task { model.reload() }
        }
        .defaultSize(width: 1020, height: 670)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)

        Settings {
            CalendarSyncSettings(model: calendarSync)
        }
    }
}
