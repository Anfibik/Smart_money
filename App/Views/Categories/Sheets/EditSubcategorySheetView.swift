import SwiftUI

struct EditSubcategorySheetView: View {
    @Environment(\.dismiss) private var dismiss

    let target: EditSubcategoryTarget
    let isEmbeddedInNavigationStack: Bool

    @Binding var editNameInput: String
    @Binding var editIconName: String

    let canSave: Bool
    let onSave: () async throws -> Void
    let onHide: (() async throws -> Void)?
    let onDelete: (() async throws -> Void)?
    let onCancel: () -> Void

    @FocusState private var isNameFocused: Bool
    @State private var errorMessage: String?
    @State private var isSubmitting = false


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

                if onHide != nil || onDelete != nil {
                    actionsSection
                } else if target.isRequired {
                    Text(AppLocalization.text("This card is required and always visible in its category."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .background(AppTheme.appBackground.ignoresSafeArea())
        .navigationTitle(AppLocalization.text("Card settings"))
        .navigationBarBackButtonHidden()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                    Button { if isEmbeddedInNavigationStack { dismiss() } else { onCancel() } } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel(AppLocalization.text("Back"))
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(AppLocalization.text("Done"), action: dismissKeyboard)
            }
        }
        .disabled(isSubmitting)
        .interactiveDismissDisabled(isSubmitting)
        .alert(AppLocalization.text("Changes not saved"), isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button(AppLocalization.text("OK")) { errorMessage = nil }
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
        managementSection(title: AppLocalization.text("Card details"), systemImage: "slider.horizontal.3") {
            SubcategoryIconPickerView(selectedIconName: $editIconName)
            TextField(AppLocalization.text("Name"), text: $editNameInput)
                .textFieldStyle(.roundedBorder)
                .focused($isNameFocused)
            Button(AppLocalization.text("Save details"), action: saveParameters)
                .buttonStyle(.bordered)
                .disabled(!canSave)
        }
    }

    private var actionsSection: some View {
        let hideAction: (() -> Void)? = onHide == nil ? nil : { hideCard() }
        let deleteAction: (() -> Void)? = onDelete == nil ? nil : { deleteCard() }
        return CardManagementActionsView(onHide: hideAction, onDelete: deleteAction)
    }

    private func hideCard() {
        performAction(onHide, failureMessage: AppLocalization.text("Could not hide the card. Try again. No data was changed."))
    }

    private func deleteCard() {
        performAction(onDelete, failureMessage: AppLocalization.text("Could not save changes. The card was not deleted."))
    }

    private func performAction(_ action: (() async throws -> Void)?, failureMessage: String) {
        guard let action else { return }
        dismissKeyboard()
        Task {
            guard !isSubmitting else { return }
            isSubmitting = true
            defer { isSubmitting = false }
            do { try await action() }
            catch { errorMessage = failureMessage }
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
            } catch { errorMessage = AppLocalization.text("Could not save settings. Your entries are still in the form.") }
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
