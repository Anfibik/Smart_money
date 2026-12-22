import SwiftUI

struct IncomeEntryPanelView: View {
    @Binding var draft: IncomeEntryDraft
    let currencyCode: String
    let onSubmit: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            AmountEntryCardView(amountInput: $draft.amountInput, currencyCode: currencyCode)
                .accessibilityIdentifier("income.amountCard")

            AmountKeypadView(
                amountInput: $draft.amountInput,
                canSubmit: draft.canSubmit,
                submitTitle: AppLocalization.text("Deposit"),
                disabledSubmitTitle: AppLocalization.text("Enter an amount"),
                onSubmit: onSubmit,
                showsSecondaryButton: false,
                onCancel: onCancel
            )
        }
        .accessibilityIdentifier("income.entryPanel")
    }
}
