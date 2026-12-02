import SwiftUI
import TimeTrackerCore

struct EntryEditor: View {
    @ObservedObject var model: TrackerModel
    let entry: TimeEntry

    @Environment(\.dismiss) private var dismiss
    @State private var description: String
    @State private var projectID: UUID?
    @State private var billable: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var saveFailed = false

    init(model: TrackerModel, entry: TimeEntry) {
        self.model = model
        self.entry = entry
        _description = State(initialValue: entry.description)
        _projectID = State(initialValue: entry.projectID)
        _billable = State(initialValue: entry.billable)
        _start = State(initialValue: entry.timeInterval.start)
        _end = State(initialValue: entry.timeInterval.end ?? entry.timeInterval.start)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit entry").font(.title2.weight(.semibold))
            Form {
                TextField("Activity", text: $description)
                Picker("Project", selection: $projectID) {
                    Text("No project").tag(nil as UUID?)
                    if let id = entry.projectID, !model.projects.contains(where: { $0.id == id }) {
                        Text("Unavailable project").tag(Optional(id))
                    }
                    ForEach(model.projects) { project in
                        Text(project.name).tag(Optional(project.id))
                    }
                }
                Toggle("Billable", isOn: $billable)
                DatePicker("Start", selection: $start)
                DatePicker("End", selection: $end)
            }

            if end < start {
                Text("The end time must be on or after the start time.")
                    .foregroundStyle(.orange)
            } else if saveFailed, let error = model.error {
                Text(error).foregroundStyle(.orange)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(24)
        .frame(width: 440)
    }

    private var canSave: Bool {
        let name = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return end >= start && (entry.description.isEmpty || !name.isEmpty)
    }

    private func save() {
        if model.edit(entry, description: description, projectID: projectID,
                      billable: billable, start: start, end: end) {
            dismiss()
        } else {
            saveFailed = true
        }
    }
}
