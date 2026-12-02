import SwiftUI
import TimeTrackerCore

struct EntryHistoryView: View {
    private struct Day: Identifiable {
        let date: Date
        let entries: [TimeEntry]

        var id: Date { date }
        var seconds: Int { entries.reduce(0) { $0 + EntryHistoryView.seconds(for: $1) } }
    }

    struct Activity: Identifiable {
        struct Key: Hashable {
            let day: Date
            let name: String
            let projectID: UUID?

            init(day: Date, entry: TimeEntry) {
                self.day = day
                name = entry.normalizedDescription
                projectID = entry.projectID
            }
        }

        let id: Key
        let entries: [TimeEntry]
        var seconds: Int { entries.reduce(0) { $0 + EntryHistoryView.seconds(for: $1) } }

        static func groups(for entries: [TimeEntry], on day: Date) -> [Activity] {
            var order: [Key] = []
            var groups: [Key: [TimeEntry]] = [:]
            for entry in entries {
                let key = Key(day: day, entry: entry)
                if groups[key] == nil { order.append(key) }
                groups[key, default: []].append(entry)
            }
            return order.compactMap { key in groups[key].map { Activity(id: key, entries: $0) } }
        }
    }

    @ObservedObject var model: TrackerModel
    @State private var expansion: [Date: Bool] = [:]
    @State private var expandedActivities: Set<Activity.Key> = []
    @State private var entryToEdit: TimeEntry?
    @State private var entryToDelete: TimeEntry?
    @State private var showDeleteConfirmation = false
    private let calendar = Calendar.current

    private var days: [Day] {
        Dictionary(grouping: model.completed) { calendar.startOfDay(for: $0.timeInterval.start) }
            .map { Day(date: $0.key, entries: $0.value) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        let days = days
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Entries").font(.system(size: 23, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let today = days.first(where: { calendar.isDateInToday($0.date) }) {
                    Text("Today · " + Self.duration(today.seconds))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            if days.isEmpty {
                Text("No completed entries yet.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(days) { day in
                        daySection(day, initiallyExpanded: day.id == days.first?.id)
                    }
                }
            }
        }
        .sheet(item: $entryToEdit) { EntryEditor(model: model, entry: $0) }
        .alert("Delete entry?", isPresented: $showDeleteConfirmation, presenting: entryToDelete) { entry in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { model.remove(entry) }
        } message: { entry in
            Text("“\(entry.title)” will be permanently removed.")
        }
    }

    private func daySection(_ day: Day, initiallyExpanded: Bool) -> some View {
        let expanded = expansion[day.id] ?? initiallyExpanded
        let relativeDay = calendar.isDateInToday(day.date) ? "Today"
            : calendar.isDateInYesterday(day.date) ? "Yesterday" : nil
        let date = day.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return VStack(spacing: 0) {
            Button {
                expansion[day.id] = !expanded
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 14)
                        .accessibilityHidden(true)
                    Text(relativeDay ?? date).fontWeight(.semibold)
                    if relativeDay != nil {
                        Text(date).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Self.duration(day.seconds)).fontWeight(.semibold).monospacedDigit()
                }
                .font(.system(size: 15))
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(.primary.opacity(expanded ? 0.05 : 0.015))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")

            if expanded {
                let activities = Activity.groups(for: day.entries, on: day.date)
                LazyVStack(spacing: 0) {
                    ForEach(activities) { activity in
                        if let entry = activity.entries.first {
                            if activity.entries.count > 1 {
                                activitySection(activity, representative: entry)
                            } else {
                                entryRow(entry)
                            }
                        }
                        if activity.id != activities.last?.id {
                            Divider().padding(.horizontal, 12)
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.09))
                .allowsHitTesting(false)
        }
    }

    private func activitySection(_ activity: Activity, representative entry: TimeEntry) -> some View {
        let expanded = expandedActivities.contains(activity.id)
        return VStack(spacing: 0) {
            Button {
                if expanded {
                    expandedActivities.remove(activity.id)
                } else {
                    expandedActivities.insert(activity.id)
                }
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 29, height: 29)
                        .background(.primary.opacity(0.06), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                        projectLabel(entry)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(Self.duration(activity.seconds)).font(.system(size: 14, weight: .semibold))
                        Text("\(activity.entries.count) sessions")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")

            if expanded {
                ForEach(activity.entries) { session in
                    Divider().padding(.leading, 50).padding(.trailing, 12)
                    entryRow(session).padding(.leading, 28)
                }
            }
        }
    }

    private func entryRow(_ entry: TimeEntry) -> some View {
        HStack(spacing: 14) {
            Button { restart(entry) } label: {
                entryDetails(entry)
            }
            .buttonStyle(.plain)
            .disabled(model.running != nil)
            .help("Restart timer")

            Menu {
                Button { restart(entry) } label: { Label("Restart timer", systemImage: "play") }
                    .disabled(model.running != nil)
                Button { entryToEdit = entry } label: { Label("Edit entry", systemImage: "pencil") }
                Divider()
                Button(role: .destructive) {
                    entryToDelete = entry
                    showDeleteConfirmation = true
                } label: {
                    Label("Delete entry", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Actions for " + entry.title)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
    }

    private func entryDetails(_ entry: TimeEntry) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 29, height: 29)
                .background(.primary.opacity(0.06), in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).font(.system(size: 14, weight: .medium)).lineLimit(2)
                projectLabel(entry)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 3) {
                Text(Self.duration(Self.seconds(for: entry)))
                    .font(.system(size: 14, weight: .medium)).monospacedDigit()
                if let end = entry.timeInterval.end {
                    let startText = entry.timeInterval.start.formatted(date: .omitted, time: .shortened)
                    let endText = end.formatted(date: .omitted, time: .shortened)
                    Text("\(startText) – \(endText)")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func projectLabel(_ entry: TimeEntry) -> some View {
        if let project = model.projects.first(where: { $0.id == entry.projectID }) {
            Label {
                Text(project.name).lineLimit(1)
            } icon: {
                Circle().fill(model.projectColors[project.id]).frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        }
    }

    private func restart(_ entry: TimeEntry) {
        model.start(description: entry.description, copying: entry)
    }

    static func seconds(for entry: TimeEntry, through date: Date? = nil) -> Int {
        let end = entry.timeInterval.end ?? date ?? entry.timeInterval.start
        return max(0, Int(end.timeIntervalSince(entry.timeInterval.start)))
    }

    static func duration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60 % 60
        let hours = seconds / 3600
        if hours == 0 { return "\(minutes)m" }
        if minutes == 0 { return "\(hours)h" }
        return "\(hours)h \(minutes)m"
    }

    static func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
}
