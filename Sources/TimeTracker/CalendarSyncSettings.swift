import SwiftUI
import TimeTrackerCore

@MainActor
final class CalendarSyncModel: ObservableObject {
    @Published private(set) var destination: CalendarDestination?
    @Published private(set) var calendars: [CalendarDestination]?
    @Published private(set) var isLoadingCalendars = false
    @Published private(set) var isSyncing = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var error: String?

    private let eventStore: CalendarEventStore
    private let defaults: UserDefaults
    private let destinationKey = "calendarSyncDestination"
    private var needsSync = false

    init(localStore: LocalStore, defaults: UserDefaults = .standard) {
        eventStore = CalendarEventStore(localStore: localStore)
        self.defaults = defaults
        if let saved = defaults.dictionary(forKey: destinationKey),
           let id = saved["id"] as? String, let name = saved["name"] as? String,
           let account = saved["account"] as? String {
            destination = CalendarDestination(id: id, name: name, account: account)
        }
    }

    func loadCalendars(requestAccess: Bool = false) async {
        guard !isLoadingCalendars, destination == nil else { return }
        isLoadingCalendars = true
        defer { isLoadingCalendars = false }
        do {
            calendars = try await eventStore.calendars(requestAccess: requestAccess)
            error = nil
        } catch {
            calendars = nil
            self.error = error.localizedDescription
        }
    }

    func enable(_ calendarID: String) {
        guard destination == nil, let calendar = calendars?.first(where: { $0.id == calendarID }) else { return }
        defaults.set(["id": calendar.id, "name": calendar.name, "account": calendar.account],
                     forKey: destinationKey)
        destination = calendar
        requestSync()
    }

    func disable() {
        guard !isSyncing else { return }
        defaults.removeObject(forKey: destinationKey)
        destination = nil
        lastSyncedAt = nil
        error = nil
    }

    func requestSync() {
        guard let destination else { return }
        needsSync = true
        guard !isSyncing else { return }
        isSyncing = true
        Task {
            while needsSync {
                needsSync = false
                do {
                    try await eventStore.sync(to: destination)
                    lastSyncedAt = Date()
                    error = nil
                } catch {
                    self.error = "Calendar sync failed. \(error.localizedDescription)"
                }
            }
            isSyncing = false
        }
    }
}

struct CalendarSyncSettings: View {
    @ObservedObject var model: CalendarSyncModel
    @State private var selectedID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Calendar Sync", systemImage: "calendar")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Show completed Time Tracker entries in Apple Calendar. Each session includes its task name, start and end times, project, and duration.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let destination = model.destination {
                activeSync(destination)
            } else {
                setup
            }

            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .frame(width: 460)
        .task { await model.loadCalendars() }
    }

    private func activeSync(_ destination: CalendarDestination) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(destination.label).font(.headline)
            if model.isSyncing {
                ProgressView("Syncing completed entries…").controlSize(.small)
            } else if let lastSyncedAt = model.lastSyncedAt, model.error == nil {
                Text("Last synced \(lastSyncedAt.formatted(date: .abbreviated, time: .shortened))")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Sync Now", action: model.requestSync)
                Button("Turn Off Sync") {
                    model.disable()
                    Task { await model.loadCalendars() }
                }
            }
            .disabled(model.isSyncing)
            Text("Turning off sync leaves the events already in Calendar.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let calendars = model.calendars {
                Text("Choose a calendar for completed entries, including your existing history. For a separate calendar, create one in Calendar using File › New Calendar.")
                    .fixedSize(horizontal: false, vertical: true)
                Picker("Destination calendar", selection: $selectedID) {
                    Text("Select a calendar").tag(nil as String?)
                    ForEach(calendars) { calendar in
                        Text(calendar.label).tag(Optional(calendar.id))
                    }
                }
                HStack {
                    Button("Refresh Calendars") { Task { await model.loadCalendars() } }
                    Spacer()
                    Button("Enable Sync") {
                        if let selectedID { model.enable(selectedID) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!calendars.contains(where: { $0.id == selectedID }))
                }
            } else {
                Text("Full Calendar access lets Time Tracker find, update, and remove the events it creates in your chosen calendar.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Allow Calendar Access") { Task { await model.loadCalendars(requestAccess: true) } }
            }
        }
        .disabled(model.isLoadingCalendars)
    }
}
