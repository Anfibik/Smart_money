import SwiftUI

/// Общий ввод суммы для доходов, расходов и финансовых операций.
struct AmountEntryCardView: View {
    @Binding var amountInput: String
    let currencyCode: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var amountDisplay: String { amountInput.isEmpty ? "0" : amountInput }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // The currency code carries the meaning; omit the decorative
                // icon here to keep both the amount and history readable.
                HStack(spacing: 12) {
                    currencyLabel.foregroundStyle(.white.opacity(0.95))
                    Spacer(minLength: 0)
                    amountLabel
                    deleteButton
                }
            } else {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Image(systemName: "banknote").font(.title2.weight(.semibold))
                        currencyLabel
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white.opacity(0.95))
                    Rectangle()
                        .fill(.white.opacity(0.55))
                        .frame(width: 1, height: 46)
                    Spacer(minLength: 8)
                    amountLabel
                    deleteButton
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 82)
        .fixedSize(horizontal: false, vertical: true)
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

    private var currencyLabel: some View {
        Text(currencyCode)
            .font(.caption.weight(.semibold))
            .fixedSize()
            .layoutPriority(1)
    }

    private var amountLabel: some View {
        Text(amountDisplay)
            .font(.system(size: 48, weight: .light, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.45)
            .foregroundStyle(.white)
            .contentTransition(.numericText())
    }

    private var deleteButton: some View {
        Button {
            removeLastAmountCharacter()
        } label: {
            Image(systemName: "delete.left.fill")
                .font(dynamicTypeSize.isAccessibilitySize
                      ? .system(size: 24, weight: .semibold)
                      : .title2.weight(.semibold))
                .foregroundStyle(.white.opacity(amountInput.isEmpty ? 0.35 : 0.95))
        }
        .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? 44 : nil,
               minHeight: dynamicTypeSize.isAccessibilitySize ? 44 : nil)
        .disabled(amountInput.isEmpty)
    }

    private func removeLastAmountCharacter() {
        guard !amountInput.isEmpty else { return }
        amountInput.removeLast()
        amountInput = CurrencyInputFormatter.sanitized(amountInput)
    }
}
