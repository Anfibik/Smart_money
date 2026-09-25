import SwiftUI

struct AddSubcategorySheetView: View {
    @ObservedObject var model: AppBudgetViewModel
    let target: AddSubcategoryTarget
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var icon = SubcategoryIconCatalog.fallbackSymbol
    private var category: SharedExpenseCategoryKind { target.type == .essentials ? .essentials : .wants }

    var body: some View {
        NavigationStack {
            Form {
                let hidden = model.expenseCards(in: category, visible: false)
                if !hidden.isEmpty {
                    Section("Скрытые карточки") {
                        ForEach(hidden) { card in
                            Button {
                                Task {
                                    do {
                                        try await model.performSavedAction {
                                            try model.setExpenseCardVisibility(true, cardID: card.id, in: category)
                                        }
                                    } catch { model.showOperationError(error) }
                                }
                            } label: { Label(card.name, systemImage: card.iconName) }
                        }
                    }
                }
                if target.allowsCustomCardCreation {
                    Section("Новая карточка") {
                        TextField("Название", text: $name)
                        SubcategoryIconPickerView(selectedIconName: $icon)
                        Button("Добавить карточку") {
                            Task {
                                do {
                                    try await model.performSavedAction {
                                        _ = try model.addCustomSubcategory(categoryType: target.type, name: name,
                                            iconName: icon, percentage: 0, minLimit: 0, maxLimit: 0, priority: .low).get()
                                    }
                                    dismiss()
                                } catch { model.showOperationError(error) }
                            }
                        }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle(target.allowsCustomCardCreation ? "Карточки" : "Скрытые карточки")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Назад") { dismiss() }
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
            Text("Значок")
                .font(.subheadline.weight(.semibold))

            Button {
                isPickerPresented = true
            } label: {
                HStack(spacing: 8) {
                    Text("Иконка")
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

private struct SubcategoryIconPickerSheetView: View {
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
            .navigationTitle("Выбор иконки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") {
                        isPresented = false
                    }
                }
            }
        }
    }
}
