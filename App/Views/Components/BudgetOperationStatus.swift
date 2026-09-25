import SwiftUI

private struct BudgetOperationStatus: ViewModifier {
    @ObservedObject var model: AppBudgetViewModel

    func body(content: Content) -> some View {
        content
            .disabled(model.isSaving)
            .interactiveDismissDisabled(model.isSaving)
            .overlay {
                if model.isSaving {
                    ProgressView("Сохранение…")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
            }
            .alert("Операция не выполнена", isPresented: Binding(
                get: { model.operationError != nil },
                set: { if !$0 { model.operationError = nil } }
            )) {
                Button("Понятно") { model.operationError = nil }
            } message: {
                Text(model.operationError ?? "")
            }
    }
}

extension View {
    func budgetOperationStatus(_ model: AppBudgetViewModel) -> some View {
        modifier(BudgetOperationStatus(model: model))
    }
}
