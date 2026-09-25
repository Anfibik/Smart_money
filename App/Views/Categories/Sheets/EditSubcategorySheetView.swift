import SwiftUI

struct EditSubcategorySheetView: View {
    @Environment(\.dismiss) private var dismiss

    let target: EditSubcategoryTarget
    let isEmbeddedInNavigationStack: Bool

    @Binding var editNameInput: String
    @Binding var editIconName: String

    let canSave: Bool
    let onSave: () async throws -> Void
    let onDelete: (() async throws -> Void)?
    let onCancel: () -> Void

    @FocusState private var isNameFocused: Bool
    @State private var errorMessage: String?
    @State private var isSubmitting = false
    @State private var isDeleteConfirmationPresented = false


    @ViewBuilder
    var body: some View {
        if isEmbeddedInNavigationStack {
            managementContent
        } else {
            NavigationStack {
                managementContent
            }
        }
    }

    private var managementContent: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                if !target.isSystem {
                    parametersSection
                }

                if onDelete != nil {
                    deletionSection
                } else if target.isRequired {
                    Text("Эта карточка обязательна и всегда отображается в категории.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .background(AppTheme.appBackground.ignoresSafeArea())
        .navigationTitle("Настройка карточки")
        .navigationBarBackButtonHidden()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                    Button { if isEmbeddedInNavigationStack { dismiss() } else { onCancel() } } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Назад")
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Готово", action: dismissKeyboard)
            }
        }
        .confirmationDialog(
            target.hidesInsteadOfDeletes ? "Скрыть карточку?" : "Удалить карточку?",
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(target.hidesInsteadOfDeletes ? "Скрыть карточку" : "Удалить карточку", role: .destructive) {
                Task {
                    guard !isSubmitting else { return }
                    isSubmitting = true
                    defer { isSubmitting = false }
                    do { try await onDelete?() }
                    catch { errorMessage = "Не удалось сохранить изменения. Карточка не удалена." }
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            if target.hidesInsteadOfDeletes {
                Text("Карточку можно будет вернуть через кнопку «+». История расходов сохранится.")

            } else {
                Text("Карточка исчезнет из списка. Её история и прошлые отчёты сохранятся.")
            }
        }
        .disabled(isSubmitting)
        .interactiveDismissDisabled(isSubmitting)
        .alert("Изменения не сохранены", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("Понятно") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
        .onAppear {
            if editIconName.isEmpty {
                editIconName = SubcategoryIconCatalog.selectableSymbols.first ?? SubcategoryIconCatalog.fallbackSymbol
            }
            if !isEmbeddedInNavigationStack, !target.isSystem {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    isNameFocused = true
                }
            }
        }
    }

    private var parametersSection: some View {
        managementSection(title: "Параметры карточки", systemImage: "slider.horizontal.3") {
            SubcategoryIconPickerView(selectedIconName: $editIconName)
            TextField("Название", text: $editNameInput)
                .textFieldStyle(.roundedBorder)
                .focused($isNameFocused)
            Button("Сохранить параметры", action: saveParameters)
                .buttonStyle(.bordered)
                .disabled(!canSave)
        }
    }

    private var deletionSection: some View {
        managementSection(
            title: target.hidesInsteadOfDeletes ? "Отображение" : "Удаление",
            systemImage: target.hidesInsteadOfDeletes ? "eye.slash" : "trash"
        ) {
            Text(target.hidesInsteadOfDeletes
                ? "Карточка исчезнет из категории, но её история и расходы сохранятся. Вернуть её можно через кнопку «+»."
                : "Карточка будет архивирована. История и итоги прошлых месяцев сохранятся.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(target.hidesInsteadOfDeletes ? "Скрыть карточку" : "Удалить карточку", role: .destructive) {
                isDeleteConfirmationPresented = true
            }
            .buttonStyle(.bordered)
        }
    }

    private func managementSection<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(Color.primary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func saveParameters() {
        Task {
            guard !isSubmitting else { return }
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                try await onSave()
                if isEmbeddedInNavigationStack { dismiss() }
            } catch { errorMessage = "Не удалось сохранить параметры. Введённые значения сохранены в форме." }
        }
    }

    private func dismissKeyboard() {
        isNameFocused = false
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }

}
