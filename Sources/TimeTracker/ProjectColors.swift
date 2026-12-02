import SwiftUI
import TimeTrackerCore

struct ProjectColors {
    let projects: [Project]

    subscript(projectID: UUID?) -> Color {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else {
            return .secondary
        }
        if let color = projects[index].color { return color.swatch }
        let palette = ProjectColor.allCases
        if palette.indices.contains(index) { return palette[index].swatch }

        let hue = (Double(index) * 0.618033988749895).truncatingRemainder(dividingBy: 1)
        return Color(hue: hue, saturation: 0.65, brightness: 0.78)
    }
}

extension ProjectColor {
    var title: String { rawValue.capitalized }

    var swatch: Color {
        switch self {
        case .blue: return .blue
        case .purple: return .purple
        case .teal: return .teal
        case .orange: return .orange
        case .pink: return .pink
        case .indigo: return .indigo
        case .green: return .green
        case .red: return .red
        }
    }
}
