import SwiftUI
import MacHideCore

struct VisibilityBadgeView: View {
    let status: VisibilityStatus

    private var badgeColor: Color {
        switch status {
        case .visible:
            return .green
        case .hiddenByFlag:
            return .orange
        case .hiddenByDotPrefix:
            return .purple
        case .hiddenByBoth:
            return .pink
        }
    }

    private var iconName: String {
        switch status {
        case .visible:
            return "eye"
        case .hiddenByFlag:
            return "flag.fill"
        case .hiddenByDotPrefix:
            return "circle.dotted"
        case .hiddenByBoth:
            return "eye.slash.fill"
        }
    }

    var body: some View {
        Label(status.shortLabel, systemImage: iconName)
            .font(.caption.weight(.medium))
            .foregroundStyle(badgeColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(badgeColor.opacity(0.15), in: Capsule())
            .help(status.explanation)
    }
}
