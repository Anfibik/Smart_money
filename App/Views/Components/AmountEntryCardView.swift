import SwiftUI

/// Общий ввод суммы для расхода и операций финансовой подушки.
struct AmountEntryCardView: View {
    @Binding var amountInput: String
    let currencyCode: String

    private var amountDisplay: String { amountInput.isEmpty ? "0" : amountInput }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "banknote")
                    .font(.title2.weight(.semibold))

                Text(currencyCode)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white.opacity(0.95))

            Rectangle()
                .fill(.white.opacity(0.55))
                .frame(width: 1)
                .padding(.vertical, 8)

            Spacer(minLength: 8)

            Text(amountDisplay)
                .font(.system(size: 48, weight: .light, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .foregroundStyle(.white)
                .contentTransition(.numericText())

            Button {
                removeLastAmountCharacter()
            } label: {
                Image(systemName: "delete.left.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white.opacity(amountInput.isEmpty ? 0.35 : 0.95))
            }
            .disabled(amountInput.isEmpty)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 82)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.40, green: 0.78, blue: 0.55),
                    Color(red: 0.27, green: 0.66, blue: 0.46)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func removeLastAmountCharacter() {
        guard !amountInput.isEmpty else { return }
        amountInput.removeLast()
        amountInput = CurrencyInputFormatter.sanitized(amountInput)
    }
}
