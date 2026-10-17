import SwiftUI

struct CardManagementActionsView: View {
    let onHide: (() -> Void)?
    let onDelete: (() -> Void)?

    var body: some View {
        HStack(spacing: 16) {
            if let onHide {
                actionButton(title: AppLocalization.text("Hide"), systemImage: "eye.slash",
                             tint: AppTheme.accent, action: onHide)
                    .accessibilityIdentifier("card.hide")
            }
            if let onDelete {
                actionButton(title: AppLocalization.text("Delete"), systemImage: "trash",
                             tint: AppTheme.negative, role: .destructive, action: onDelete)
                    .accessibilityIdentifier("card.delete")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func actionButton(title: String, systemImage: String, tint: Color,
                              role: ButtonRole? = nil, action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(AppTheme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
