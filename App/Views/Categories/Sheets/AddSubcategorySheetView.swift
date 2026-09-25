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

struct ForcedCoverageSheetView: View {
    let title: String
    let subtitle: String
    let currencyCode: String
    let requirement: CategoryCoverageRequirement
    let onConfirm: ([UUID: Double]) -> Void
    let onCancel: () -> Void

    @State private var allocations: [UUID: String] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Text("Нужно покрыть: \(currency(requirement.shortageAmount))")
                            .font(.headline)

                        Text("Выбрано: \(currency(selectedTotal))")
                            .font(.subheadline)
                            .foregroundStyle(isSelectionValid ? AnyShapeStyle(.secondary) : AnyShapeStyle(AppTheme.warning))
                    }
                    .padding()
                    .background(AppTheme.panelBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    ForEach(requirement.candidates) { candidate in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Image(systemName: candidate.iconName)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(candidate.name)
                                        .font(.subheadline.weight(.medium))
                                    Text("Доступно: \(currency(candidate.availableAmount))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }

                            CurrencyInput(
                                text: binding(for: candidate),
                                placeholder: "Сумма списания",
                                currencyCode: currencyCode,
                                showsDoneButton: false
                            )
                        }
                        .padding()
                        .background(AppTheme.panelBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    if !isSelectionValid {
                        Text("Суммы должны точно покрывать задачу и не превышать доступное в каждой карточке.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.negative)
                    }
                }
                .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Подтвердить") {
                        onConfirm(resolvedAllocations)
                    }
                    .disabled(!isSelectionValid)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder),
                            to: nil,
                            from: nil,
                            for: nil
                        )
                    }
                }
            }
        }
    }

    private var resolvedAllocations: [UUID: Double] {
        requirement.candidates.reduce(into: [:]) { partialResult, candidate in
            let amount = parsedAmount(allocations[candidate.id] ?? "")
            if amount > 0 {
                partialResult[candidate.id] = amount
            }
        }
    }

    private var selectedTotal: Double {
        roundToCents(resolvedAllocations.values.reduce(0, +))
    }

    private var isSelectionValid: Bool {
        guard abs(selectedTotal - requirement.shortageAmount) < 0.01 else { return false }

        for candidate in requirement.candidates {
            let amount = resolvedAllocations[candidate.id] ?? 0
            if amount > candidate.availableAmount + 0.0001 {
                return false
            }
        }

        return true
    }

    private func binding(for candidate: CategoryCoverageCandidate) -> Binding<String> {
        Binding(
            get: { allocations[candidate.id] ?? "" },
            set: { allocations[candidate.id] = $0 }
        )
    }

    private func parsedAmount(_ input: String) -> Double {
        CurrencyInputFormatter.value(from: input, allowsNegative: false)
    }

    private func roundToCents(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    private func currency(_ value: Double) -> String {
        AppCurrencyFormatter.string(value, currencyCode: currencyCode)
    }
}
