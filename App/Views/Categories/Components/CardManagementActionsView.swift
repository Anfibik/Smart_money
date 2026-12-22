import SwiftUI

enum ExpenseCardAction: CaseIterable {
    case hide, icon, rename, delete

    static func options(for card: ExpenseCardState) -> [Self] {
        allCases.filter { action in
            switch action {
            case .hide: !card.isRequired
            case .icon, .rename, .delete: card.kind == .custom
            }
        }
    }

    var title: String {
        switch self {
        case .hide: AppLocalization.text("Hide card")
        case .icon: AppLocalization.text("Change icon")
        case .rename: AppLocalization.text("Rename")
        case .delete: AppLocalization.text("Delete card")
        }
    }

    var symbol: String {
        switch self {
        case .hide: "eye.slash"
        case .icon: "photo"
        case .rename: "pencil"
        case .delete: "trash"
        }
    }
}

struct CardManagementActionsView: View {
    let card: ExpenseCardState
    let select: (ExpenseCardAction) -> Void

    var body: some View {
        Menu {
            ForEach(ExpenseCardAction.options(for: card), id: \.self) { action in
                Button(role: action == .delete ? .destructive : nil) {
                    select(action)
                } label: {
                    Label(action.title, systemImage: action.symbol)
                }
            }
        } label: {
            Image(systemName: "gearshape")
                .frame(width: 44, height: 44)
                .accessibilityLabel(AppLocalization.text("Settings"))
        }
        .menuOrder(.fixed)
    }
}
