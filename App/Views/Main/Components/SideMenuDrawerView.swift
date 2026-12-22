import SwiftUI

struct SideMenuItemDescriptor: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    let isEnabled: Bool

    init(
        id: String,
        title: String,
        systemImage: String,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.isEnabled = isEnabled
    }
}

struct SideMenuDrawerView: View {
    let items: [SideMenuItemDescriptor]
    @Binding var displayMode: CategoryDisplayMode
    let onSelectItem: (SideMenuItemDescriptor) -> Void
    let onReset: () -> Void

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                menuContent
                    .frame(minHeight: max(0, geometry.size.height - 24), alignment: .top)
                    .padding(12)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(AppTheme.sideMenuBackground)
    }

    private var menuContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppLocalization.text("Menu"))
                .font(.headline)

            if items.isEmpty {
                Text(AppLocalization.text("Menu items will appear here"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(items) { item in
                    Button {
                        onSelectItem(item)
                    } label: {
                        Label(item.title, systemImage: item.systemImage)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!item.isEnabled)
                    .opacity(item.isEnabled ? 1 : 0.45)
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                sectionLine
                Text(AppLocalization.text("View"))
                    .font(.subheadline.weight(.semibold))
                    .fixedSize()
                    .accessibilityAddTraits(.isHeader)
                sectionLine
            }

            VStack(spacing: 0) {
                ForEach(CategoryDisplayMode.allCases) { mode in
                    Button {
                        displayMode = mode
                    } label: {
                        HStack(spacing: 6) {
                            Text(mode.title)
                                .font(.subheadline)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.semibold))
                                .opacity(displayMode == mode ? 1 : 0)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(displayMode == mode ? AppTheme.accent : AppTheme.primaryText)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(displayMode == mode ? .isSelected : [])
                    .accessibilityIdentifier("menu.view.\(mode.rawValue)")
                }
            }

            Button(role: .destructive, action: onReset) {
                Label(AppLocalization.text("Reset"), systemImage: "xmark.circle.fill")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var sectionLine: some View {
        Rectangle()
            .fill(AppTheme.primaryText.opacity(0.3))
            .frame(maxWidth: .infinity)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}
