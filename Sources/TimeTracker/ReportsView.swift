import Charts
import SwiftUI
import TimeTrackerCore

struct ReportsView: View {
    let entries: [TimeEntry]
    let projects: [Project]
    let colors: ProjectColors

    @Environment(\.calendar) private var calendar
    @State private var period: TimeReport.Period = .week
    @State private var selectedDate: Date?

    var body: some View {
        let now = Date()
        let date = selectedDate ?? now
        let report = TimeReport(entries: entries, period: period, containing: date, calendar: calendar)
        let isCurrent = calendar.isDate(date, equalTo: now, toGranularity: period.calendarComponent)

        VStack(alignment: .leading, spacing: 18) {
            Picker("Report period", selection: $period) {
                Text("Weekly").tag(TimeReport.Period.week)
                Text("Monthly").tag(TimeReport.Period.month)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 190)

            HStack(spacing: 10) {
                if let first = report.days.first, let last = report.days.last {
                    Text(periodTitle(from: first.date, through: last.date))
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                }

                Spacer()
                if !isCurrent {
                    Button("Current") { selectedDate = nil }
                        .help("Go to the current period")
                }
                Button { movePeriod(by: -1, from: date, now: now) } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("Previous period")
                .help("Previous period")

                Button { movePeriod(by: 1, from: date, now: now) } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel("Next period")
                .help("Next period")
                .disabled(isCurrent)
            }

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Hours per day").font(.headline)
                    Spacer()
                    Text(report.totalDuration == 0 ? "0h total" : EntryHistoryView.duration(Int(report.totalDuration)) + " total")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }

                dailyChart(report.days)
                    .frame(height: 270)

                if report.totalDuration > 0 {
                    projectLegend(report.days)
                } else {
                    Text("No completed time in this period.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(.primary.opacity(0.09))
                    .allowsHitTesting(false)
            }
        }
    }

    private func dailyChart(_ days: [TimeReport.Day]) -> some View {
        let axisIndices = days.indices.filter { period == .week || $0.isMultiple(of: 5) }
        let maxHours = max(1, (days.map(\.hours).max() ?? 0) * 1.1)
        let bars = days.map(BarSegment.stack)
        let projectNames = Dictionary(projects.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })

        return Chart {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                ForEach(bars[index]) { segment in
                    RectangleMark(
                        xStart: .value("Day", Double(index) - BarSegment.halfWidth),
                        xEnd: .value("Day", Double(index) + BarSegment.halfWidth),
                        yStart: .value("Hours", segment.hours.lowerBound),
                        yEnd: .value("Hours", segment.hours.upperBound)
                    )
                    .foregroundStyle(colors[segment.projectID])
                    .accessibilityLabel(segment.projectName(in: projectNames))
                    .accessibilityValue(
                        day.date.formatted(date: .complete, time: .omitted) + ", " +
                        segment.durationText
                    )
                }
            }
        }
        .chartXScale(domain: -0.5...(Double(days.count) - 0.5), range: .plotDimension(padding: 8))
        .chartYScale(domain: 0...maxHours, range: .plotDimension(padding: 0))
        .chartXAxis {
            AxisMarks(values: axisIndices.map(Double.init)) { value in
                AxisTick()
                if let position = value.as(Double.self), days.indices.contains(Int(position)) {
                    AxisValueLabel {
                        let date = days[Int(position)].date
                        if period == .week {
                            Text(date, format: .dateTime.weekday(.abbreviated))
                        } else {
                            Text(date, format: .dateTime.day())
                        }
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
                AxisGridLine()
                if let hours = value.as(Double.self) {
                    AxisValueLabel {
                        Text(hours.formatted(.number.precision(.fractionLength(0...1))) + "h")
                    }
                }
            }
        }
        .chartOverlay { proxy in
            ChartProjectTooltip(proxy: proxy, bars: bars, projectNames: projectNames)
        }
        .accessibilityLabel("Daily hours of completed entries")
    }

    private func projectLegend(_ days: [TimeReport.Day]) -> some View {
        let ids = Set(days.flatMap { $0.sessions.map { $0.entry.projectID } })
        let visibleProjects = projects.filter { ids.contains($0.id) }
        let hasUnavailableProject = ids.compactMap { $0 }.count > visibleProjects.count

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12, alignment: .leading)]) {
            ForEach(visibleProjects) { project in
                legendLabel(project.name, color: colors[project.id])
            }
            if ids.contains(nil) {
                legendLabel("No project", color: colors[nil])
            }
            if hasUnavailableProject {
                legendLabel("Unavailable project", color: colors[nil])
            }
        }
    }

    private func legendLabel(_ name: String, color: Color) -> some View {
        Label {
            Text(name).lineLimit(1)
        } icon: {
            Circle().fill(color).frame(width: 8, height: 8)
                .accessibilityHidden(true)
        }
        .font(.caption)
        .help(name)
    }

    private func periodTitle(from start: Date, through end: Date) -> String {
        if period == .month {
            return start.formatted(.dateTime.month(.wide).year())
        }
        let formatter = DateIntervalFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: start, to: end)
    }

    private func movePeriod(by offset: Int, from date: Date, now: Date) {
        guard let start = calendar.dateInterval(of: period.calendarComponent, for: date)?.start,
              let next = calendar.date(byAdding: period.calendarComponent, value: offset, to: start) else { return }
        selectedDate = calendar.isDate(next, equalTo: now, toGranularity: period.calendarComponent) ? nil : next
    }
}

struct BarSegment: Identifiable {
    struct Entry: Identifiable {
        let id: UUID
        let title: String
        let duration: TimeInterval

        var durationText: String { EntryHistoryView.duration(Int(duration)) }
    }

    static let halfWidth = 0.32
    let projectID: UUID?
    let entries: [Entry]
    let duration: TimeInterval
    let hours: Range<Double>

    var id: UUID? { projectID }
    var durationText: String { EntryHistoryView.duration(Int(duration)) }

    func projectName(in names: [UUID: String]) -> String {
        guard let projectID else { return "No project" }
        return names[projectID] ?? "Unavailable project"
    }

    static func stack(_ day: TimeReport.Day) -> [BarSegment] {
        var projects = Dictionary(grouping: day.sessions, by: \.entry.projectID)
        var elapsed: TimeInterval = 0
        return day.sessions.compactMap { session in
            let projectID = session.entry.projectID
            guard let sessions = projects.removeValue(forKey: projectID) else { return nil }
            let duration = sessions.reduce(0) { $0 + $1.duration }
            let start = elapsed / 3600
            elapsed += duration
            let entries = Dictionary(grouping: sessions, by: \.entry.normalizedDescription)
                .values.compactMap { group -> Entry? in
                    guard let entry = group.first?.entry else { return nil }
                    return Entry(id: entry.id, title: entry.title, duration: group.reduce(0) { $0 + $1.duration })
                }.sorted {
                    if $0.duration != $1.duration { return $0.duration > $1.duration }
                    return $0.title.localizedStandardCompare($1.title) == .orderedAscending
                }
            return BarSegment(projectID: projectID, entries: entries, duration: duration, hours: start..<(elapsed / 3600))
        }
    }

    static func hitTest(day: Double, hours: Double, bars: [[BarSegment]]) -> BarSegment? {
        guard let dayIndex = Int(exactly: day.rounded()), bars.indices.contains(dayIndex),
              abs(day - Double(dayIndex)) <= halfWidth
        else { return nil }
        return bars[dayIndex].first { $0.hours.contains(hours) }
    }
}

private struct ChartProjectTooltip: View {
    let proxy: ChartProxy
    let bars: [[BarSegment]]
    let projectNames: [UUID: String]

    @State private var pointer: CGPoint?

    var body: some View {
        GeometryReader { geometry in
            let plot = geometry[proxy.plotAreaFrame]
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location): pointer = location
                    case .ended: pointer = nil
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let pointer, let segment = segment(at: pointer, in: plot) {
                        let width = min(300, max(0, geometry.size.width / 2 - 8))
                        VStack(alignment: .leading, spacing: 5) {
                            tooltipRow(segment.projectName(in: projectNames), duration: segment.durationText)
                                .fontWeight(.bold)
                            ForEach(segment.entries) { entry in
                                tooltipRow(entry.title, duration: entry.durationText)
                            }
                        }
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.15))
                        }
                        .shadow(color: .black.opacity(0.16), radius: 4, y: 1)
                        .frame(width: width)
                        .offset(x: pointer.x < geometry.size.width / 2 ? geometry.size.width - width : 0, y: 6)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
        }
    }

    private func tooltipRow(_ title: String, duration: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(duration).monospacedDigit().fixedSize()
        }
    }

    private func segment(at location: CGPoint, in plot: CGRect) -> BarSegment? {
        guard plot.contains(location),
              let day = proxy.value(atX: location.x - plot.minX, as: Double.self),
              let hours = proxy.value(atY: location.y - plot.minY, as: Double.self) else { return nil }
        return BarSegment.hitTest(day: day, hours: hours, bars: bars)
    }
}
