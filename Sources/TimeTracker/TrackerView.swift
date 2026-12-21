import SwiftUI
import TimeTrackerCore

private let dashboardBlue = Color(red: 0.14, green: 0.39, blue: 0.92)

struct TrackerView: View {
    private enum Page: String, CaseIterable {
        case tracker = "Tracker"
        case reports = "Reports"
        case projects = "Projects"
        case invoices = "Invoices"

        var icon: String {
            switch self {
            case .tracker: return "play"
            case .reports: return "chart.bar.xaxis"
            case .projects: return "square.3.layers.3d"
            case .invoices: return "doc.text"
            }
        }
    }

    private struct ProjectForm: Identifiable {
        let project: Project?
        var id: UUID? { project?.id }
    }

    @ObservedObject var model: TrackerModel
    @State private var page: Page = .tracker
    @State private var description = ""
    @State private var activeProjectForm: ProjectForm?
    @State private var projectName = ""
    @State private var projectBillable = false
    @State private var projectClientID: UUID?
    @State private var projectColor: ProjectColor?
    @State private var projectSaveFailed = false
    @State private var descriptionFocused = false
    @State private var highlightedSuggestion: Int?
    @State private var suggestionsDismissed = false
    @State private var runningTitle = ""
    @State private var isEditingRunningTitle = false
    @FocusState private var runningTitleFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    pageHeader
                    if let error = model.error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if model.isLoaded {
                        switch page {
                        case .tracker:
                            if let running = model.running {
                                runningTimer(running)
                            } else {
                                newEntryInput
                            }
                            EntryHistoryView(model: model)
                        case .reports:
                            ReportsView(entries: model.completed, projects: model.projects, colors: model.projectColors)
                        case .projects:
                            projects
                        case .invoices:
                            InvoicesView(model: model)
                        }
                    } else {
                        Button("Retry loading", action: model.reload)
                    }
                }
                .padding(26)
                .frame(maxWidth: 1200, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(item: $activeProjectForm, content: projectForm)
        .onChange(of: model.running?.id) { runningID in
            if runningID == nil, page == .tracker { descriptionFocused = true }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Time Tracker", systemImage: "clock")
                .font(.system(size: 17, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.bottom, 20)

            ForEach(Page.allCases, id: \.self) { item in
                Button {
                    page = item
                } label: {
                    Label(item.rawValue, systemImage: item.icon)
                        .font(.system(size: 14, weight: .medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 11)
                        .foregroundStyle(page == item ? Color.white : Color.primary)
                        .background(page == item ? dashboardBlue : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(page == item ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 47)
        .padding(.bottom, 16)
        .frame(width: 196)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.075))
    }

    private var pageHeader: some View {
        HStack {
            Text(page.rawValue)
                .font(.system(size: 28, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if page == .projects {
                Button { openProjectForm() } label: { Label("Project", systemImage: "plus") }
                    .disabled(!model.isLoaded)
            }
        }
        .controlSize(.large)
    }

    private func runningTimer(_ entry: TimeEntry) -> some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                if let name = projectLabel(for: entry.projectID) {
                    projectBadge(name, id: entry.projectID)
                }
                if isEditingRunningTitle {
                    TextField("Untitled entry", text: $runningTitle)
                        .font(.system(size: 20, weight: .semibold))
                        .textFieldStyle(.plain)
                        .focused($runningTitleFocused)
                        .onSubmit { runningTitleFocused = false }
                        .onExitCommand {
                            runningTitle = entry.description
                            runningTitleFocused = false
                        }
                        .onAppear { runningTitleFocused = true }
                        .accessibilityLabel("Activity name")
                } else {
                    Text(entry.title)
                        .font(.system(size: 20, weight: .semibold))
                        .lineLimit(2)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: beginRenamingRunning)
                        .help("Click to rename")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Renames the running activity")
                        .accessibilityAction(named: "Rename", beginRenamingRunning)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = EntryHistoryView.seconds(for: entry, through: context.date)
                Text(EntryHistoryView.clock(seconds))
                    .font(.system(size: 42, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .accessibilityLabel("Elapsed time")
                    .accessibilityValue(EntryHistoryView.duration(seconds))
            }
            .layoutPriority(1)

            Button(action: stopRunning) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 52, height: 52)
                    .background(Color(nsColor: .controlBackgroundColor), in: Circle())
                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(isEditingRunningTitle ? nil : KeyboardShortcut(.space, modifiers: []))
            .accessibilityLabel("Stop tracking")
            .help("Stop tracking (Space)")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .timerCard()
        .onChange(of: runningTitleFocused) { focused in
            if !focused { finishRenamingRunning() }
        }
        .onDisappear(perform: finishRenamingRunning)
    }

    private var newEntryInput: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.projectColors[model.selectedProjectID])
                        .frame(width: 9, height: 9)
                        .accessibilityHidden(true)
                    Menu {
                        Picker("Project", selection: $model.selectedProjectID) {
                            Text("No project").tag(nil as UUID?)
                            ForEach(model.projects) { project in
                                Text(project.name).tag(Optional(project.id))
                            }
                        }
                        Divider()
                        Button("New project…") { openProjectForm() }
                    } label: {
                        Text(projectLabel(for: model.selectedProjectID) ?? "No project")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel("Choose project")
                    .accessibilityValue(projectLabel(for: model.selectedProjectID) ?? "No project")
                }

                SuggestingTextField(placeholder: "What are you working on?", text: $description,
                                    isFocused: $descriptionFocused, onCommand: handleDescriptionCommand)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Activity name")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: startNew) {
                Image(systemName: "play.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(dashboardBlue, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canStart)
            .opacity(canStart ? 1 : 0.45)
            .accessibilityLabel("Start tracking")
            .help("Start tracking (Return)")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .timerCard()
        .overlay {
            // Pinned by explicit offset so the list always opens below the card, never over it.
            GeometryReader { card in
                let suggestions = visibleSuggestions
                if !suggestions.isEmpty {
                    suggestionList(suggestions)
                        .frame(width: card.size.width)
                        .offset(y: card.size.height + 6)
                }
            }
        }
        .zIndex(1)
        .onAppear { descriptionFocused = true }
        .onChange(of: description) { _ in resetSuggestions() }
        .onChange(of: model.selectedProjectID) { _ in resetSuggestions() }
    }

    /// Earlier activities of the selected project matching what is typed, hidden once dismissed with Esc.
    private var suggestions: [TimeEntry] {
        TimeEntry.suggestions(matching: description, projectID: model.selectedProjectID, in: model.completed)
    }

    private var visibleSuggestions: [TimeEntry] {
        descriptionFocused && !suggestionsDismissed ? suggestions : []
    }

    private func suggestionList(_ suggestions: [TimeEntry]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, entry in
                Button { startSuggestion(entry) } label: {
                    Text(entry.title)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(index == highlightedSuggestion ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(index == highlightedSuggestion ? dashboardBlue : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { if $0 { highlightedSuggestion = index } }
                .accessibilityAddTraits(index == highlightedSuggestion ? .isSelected : [])
                .accessibilityHint("Starts tracking this activity")
            }
        }
        .padding(5)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11))
        .overlay {
            RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.12))
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Suggestions")
    }

    private func handleDescriptionCommand(_ command: SuggestingTextField.Command) -> Bool {
        let suggestions = visibleSuggestions
        switch command {
        case .down, .up:
            guard !suggestions.isEmpty else { return false }
            let step = command == .down ? 1 : -1
            let next = (highlightedSuggestion ?? (command == .down ? -1 : suggestions.count)) + step
            highlightedSuggestion = next < 0 || next >= suggestions.count ? nil : next
            return true
        case .submit:
            if let index = highlightedSuggestion, suggestions.indices.contains(index) {
                startSuggestion(suggestions[index])
            } else {
                startNew()
            }
            return true
        case .cancel:
            guard !suggestions.isEmpty else { return false }
            suggestionsDismissed = true
            highlightedSuggestion = nil
            return true
        }
    }

    private func resetSuggestions() {
        highlightedSuggestion = nil
        suggestionsDismissed = false
    }

    private func startSuggestion(_ entry: TimeEntry) {
        if model.start(description: entry.description, copying: entry) { description = "" }
    }

    private var projects: some View {
        VStack(spacing: 0) {
            if model.projects.isEmpty {
                Text("No projects yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            } else {
                ForEach(model.projects) { project in
                    HStack {
                        projectBadge(project.name, id: project.id)
                        Spacer()
                        if let client = model.billing.clients.first(where: { $0.id == project.clientID }) {
                            Text(client.contact.name).foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if project.billable {
                            Text("Billable").foregroundStyle(.secondary)
                        }
                        Button("Edit…") { openProjectForm(for: project) }
                            .accessibilityLabel("Edit \(project.name)")
                    }
                    .padding(14)
                    if project.id != model.projects.last?.id {
                        Divider().padding(.horizontal, 14)
                    }
                }
            }
        }
        .background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.09))
                .allowsHitTesting(false)
        }
    }

    private func projectForm(_ form: ProjectForm) -> some View {
        let isEditing = form.project != nil
        let save = { saveProject(form.project) }
        return VStack(alignment: .leading, spacing: 14) {
            Text(isEditing ? "Edit project" : "New project").font(.title2.weight(.semibold))
            TextField("Project name", text: $projectName)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            projectColorPicker
            Toggle("Billable", isOn: $projectBillable)
            if !model.billing.clients.isEmpty {
                Picker("Client", selection: $projectClientID) {
                    Text("No client").tag(nil as UUID?)
                    ForEach(model.billing.clients) { client in
                        Text(client.contact.name).tag(Optional(client.id))
                    }
                }
            }
            if projectSaveFailed, let error = model.error {
                Text(error).font(.callout).foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancel") { activeProjectForm = nil }
                    .keyboardShortcut(.cancelAction)
                Button(isEditing ? "Save" : "Add project", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(projectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 360)
    }

    private var projectColorPicker: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Color")
                Spacer()
                Text(projectColor?.title ?? "Automatic").foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                projectColorButton(nil)
                ForEach(ProjectColor.allCases, id: \.self) { color in
                    projectColorButton(color)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Project color")
    }

    private func projectColorButton(_ color: ProjectColor?) -> some View {
        let title = color?.title ?? "Automatic"
        let isSelected = projectColor == color
        return Button {
            projectColor = color
        } label: {
            ZStack {
                if let color {
                    Circle().fill(color.swatch).frame(width: 19, height: 19)
                } else {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 12, weight: .medium))
                }
                Circle()
                    .strokeBorder(.primary.opacity(isSelected ? 0.75 : 0.15))
                    .frame(width: 27, height: 27)
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(title)
    }

    private var canStart: Bool {
        !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func projectLabel(for id: UUID?) -> String? {
        model.projects.first { $0.id == id }?.name
    }

    private func projectBadge(_ name: String, id: UUID?) -> some View {
        Label {
            Text(name).lineLimit(1)
        } icon: {
            Circle().fill(model.projectColors[id]).frame(width: 9, height: 9)
                .accessibilityHidden(true)
        }
        .font(.system(size: 14, weight: .medium))
    }

    private func startNew() {
        if canStart, model.start(description: description) { description = "" }
    }

    private func beginRenamingRunning() {
        runningTitle = model.running?.description ?? ""
        isEditingRunningTitle = true
    }

    /// Saves the edited name, keeping the previous one when the field is left empty.
    private func finishRenamingRunning() {
        guard isEditingRunningTitle else { return }
        isEditingRunningTitle = false
        if !runningTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.renameRunning(to: runningTitle)
        }
    }

    private func stopRunning() {
        finishRenamingRunning()
        model.stop()
    }

    private func openProjectForm(for project: Project? = nil) {
        projectName = project?.name ?? ""
        projectBillable = project?.billable ?? false
        projectClientID = project?.clientID
        projectColor = project?.color
        projectSaveFailed = false
        activeProjectForm = ProjectForm(project: project)
    }

    private func saveProject(_ project: Project?) {
        guard !projectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let saved: Bool
        if let project {
            saved = model.editProject(project, name: projectName, billable: projectBillable,
                                      clientID: projectClientID, color: projectColor)
        } else {
            saved = model.addProject(name: projectName, billable: projectBillable,
                                     clientID: projectClientID, color: projectColor)
        }
        if saved {
            activeProjectForm = nil
        } else {
            projectSaveFailed = true
        }
    }
}

private extension View {
    func timerCard() -> some View {
        background(dashboardBlue.opacity(0.13), in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(dashboardBlue.opacity(0.12))
                    .allowsHitTesting(false)
            }
    }
}
