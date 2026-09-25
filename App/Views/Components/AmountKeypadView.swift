import SwiftUI

struct AmountKeypadView: View {
    @Binding var amountInput: String
    let canSubmit: Bool
    let submitTitle: String
    let disabledSubmitTitle: String
    let onSubmit: () -> Void
    var secondaryTitle: String = "Очистить"
    var canPerformSecondary: Bool? = nil
    var onSecondary: (() -> Void)? = nil
    var submitColor: Color = AppTheme.accent
    var submitForegroundColor: Color = .white
    var secondaryColor: Color? = nil
    var secondaryForegroundColor: Color = .white

    private let rows: [[AmountKeypadKey]] = [
        [.digit("1"), .digit("2"), .digit("3")],
        [.digit("4"), .digit("5"), .digit("6")],
        [.digit("7"), .digit("8"), .digit("9")],
        [.decimal, .digit("0"), .backspace]
    ]

    var body: some View {
        VStack(spacing: 7) {
            if !BudgetInputLimit.isValid(CurrencyInputFormatter.value(from: amountInput), allowsNegative: true) {
                Text(BudgetInputLimit.message).font(.caption).foregroundStyle(.red)
            }
            ForEach(rows.indices, id: \.self) { rowIndex in
                HStack(spacing: 7) {
                    ForEach(Array(rows[rowIndex].enumerated()), id: \.offset) { _, key in
                        keypadButton(key)
                    }
                }
            }

            HStack(spacing: 7) {
                Button {
                    if let onSecondary { onSecondary() } else { amountInput = "" }
                } label: {
                    Text(secondaryTitle)
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .foregroundStyle(
                    isSecondaryEnabled
                        ? enabledSecondaryForegroundColor
                        : Color.secondary
                )
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(secondaryBackgroundColor)
                .overlay {
                    if secondaryColor == nil {
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .disabled(!isSecondaryEnabled)

                Button(action: onSubmit) {
                    Text(canSubmit ? submitTitle : disabledSubmitTitle)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .foregroundStyle(canSubmit ? submitForegroundColor : Color.secondary)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(canSubmit ? submitColor : Color.secondary.opacity(0.32))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .disabled(!canSubmit)
            }
        }
    }

    private var isSecondaryEnabled: Bool {
        canPerformSecondary ?? !amountInput.isEmpty
    }

    private var enabledSecondaryForegroundColor: Color {
        secondaryColor == nil ? Color.secondary : secondaryForegroundColor
    }

    private var secondaryBackgroundColor: Color {
        guard let secondaryColor else { return AppTheme.cardBackground }
        return isSecondaryEnabled ? secondaryColor : Color.secondary.opacity(0.32)
    }

    private func keypadButton(_ key: AmountKeypadKey) -> some View {
        Button {
            handle(key)
        } label: {
            Group {
                switch key {
                case .digit(let value):
                    Text(value)
                case .decimal:
                    Text(",")
                case .backspace:
                    Image(systemName: "delete.left")
                }
            }
            .font(.system(size: key.isPrimaryInput ? 35 : 25, weight: .regular, design: .rounded))
            .monospacedDigit()
            .frame(maxWidth: .infinity, minHeight: 53)
            .foregroundStyle(Color.primary)
            .background(AppTheme.cardBackground)
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.secondary.opacity(0.28), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func handle(_ key: AmountKeypadKey) {
        switch key {
        case .digit(let value):
            amountInput = CurrencyInputFormatter.sanitized(amountInput + value)
        case .decimal:
            guard !amountInput.contains(","), !amountInput.contains(".") else { return }
            amountInput = amountInput.isEmpty ? "0," : "\(amountInput),"
        case .backspace:
            guard !amountInput.isEmpty else { return }
            amountInput.removeLast()
            amountInput = CurrencyInputFormatter.sanitized(amountInput)
        }
    }
}

private enum AmountKeypadKey: Hashable {
    case digit(String)
    case decimal
    case backspace

    var isPrimaryInput: Bool {
        switch self {
        case .digit, .decimal:
            return true
        case .backspace:
            return false
        }
    }
}
