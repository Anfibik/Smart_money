import SwiftUI

struct OnboardingFinancialGoalsView: View {
    let goals: [StartGoalInput]
    let currencyCode: String
    let onAddGoal: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Button(action: onAddGoal) {
                Image(systemName: "plus")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(AppTheme.accent)
                    .frame(maxWidth: .infinity, minHeight: 86)
                    .contentShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .background(AppTheme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityLabel(AppLocalization.text("Add financial goal"))
            .accessibilityIdentifier("onboarding.addGoal")

            ForEach(goals) { goal in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "target")
                        .font(.title3)
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(goal.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.primaryText)
                        Text(AppCurrencyFormatter.string(goal.targetAmount, currencyCode: currencyCode))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .accessibilityElement(children: .combine)
            }
        }
    }
}
