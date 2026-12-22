import SwiftUI

struct AddSubcategorySheetView: View {
    @ObservedObject var model: AppBudgetViewModel
    let target: AddSubcategoryTarget
    var onCreated: ((UUID) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = SubcategoryIconCatalog.fallbackSymbol
    private var category: SharedExpenseCategoryKind { target.type == .essentials ? .essentials : .wants }

    var body: some View {
        NavigationStack {
            Form {
                let hidden = model.expenseCards(in: category, visible: false)
                if onCreated == nil && !hidden.isEmpty {
                    Section(AppLocalization.text("Hidden cards")) {
                        ForEach(hidden) { card in
                            Button {
                                Task {
                                    do {
                                        try await model.performSavedAction {
                                            try model.setExpenseCardVisibility(true, cardID: card.id, in: category)
                                        }
                                    } catch { model.showOperationError(error) }
                                }
                            } label: { Label(card.localizedName(), systemImage: card.iconName) }
                        }
                    }
                }
                if target.allowsCustomCardCreation {
                    Section(AppLocalization.text("New card")) {
                        TextField(AppLocalization.text("Name"), text: $name)
                        SubcategoryIconPickerView(selectedIconName: $icon)
                        Button(AppLocalization.text("Add a card")) {
                            Task {
                                do {
                                    var createdID: UUID?
                                    try await model.performSavedAction {
                                        createdID = try model.addCustomSubcategory(categoryType: target.type, name: name,
                                            iconName: icon)
                                    }
                                    if let createdID { onCreated?(createdID) }
                                    dismiss()
                                } catch { model.showOperationError(error) }
                            }
                        }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle(onCreated != nil ? AppLocalization.text("New card") :
                (target.allowsCustomCardCreation ? AppLocalization.text("Cards") : AppLocalization.text("Hidden cards")))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLocalization.text("Back")) { dismiss() }
                }
            }
        }
    }
}

struct SubcategoryIconPickerView: View {
    @Binding var selectedIconName: String
    @State private var isPickerPresented = false

    private var currentIconName: String {
        let normalized = selectedIconName.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? SubcategoryIconCatalog.fallbackSymbol : normalized
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(AppLocalization.text("Card icon"))
                .font(.subheadline.weight(.semibold))

            Button {
                isPickerPresented = true
            } label: {
                HStack(spacing: 8) {
                    Text(AppLocalization.text("Icon"))
                        .font(.body)

                    Spacer(minLength: 8)

                    Image(systemName: currentIconName)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(AppTheme.cardBackground)
                )
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $isPickerPresented) {
            SubcategoryIconPickerSheetView(
                selectedIconName: $selectedIconName,
                isPresented: $isPickerPresented
            )
            .presentationDetents([.medium, .large])
        }
    }
}

struct SubcategoryIconPickerSheetView: View {
    @Binding var selectedIconName: String
    @Binding var isPresented: Bool

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(SubcategoryIconCatalog.selectableSymbols, id: \.self) { iconName in
                        Button {
                            selectedIconName = iconName
                            isPresented = false
                        } label: {
                            Image(systemName: iconName)
                                .font(.title2)
                                .frame(width: 48, height: 48)
                                .background(
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(selectedIconName == iconName ? AppTheme.accent.opacity(0.18) : AppTheme.cardBackground)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(selectedIconName == iconName ? AppTheme.accent : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(iconName)
                    }
                }
                .padding()
            }
            .navigationTitle(AppLocalization.text("Choose an icon"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppLocalization.text("Close")) {
                        isPresented = false
                    }
                }
            }
        }
    }
}
