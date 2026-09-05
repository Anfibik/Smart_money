import SwiftUI

/// Выбор подтверждается до ввода данных и не меняется в процессе онбординга.
struct StartBudgetModeSelectionView: View {
    let onComplete: (StartOnboardingConfiguration) -> Void
    @State private var selectedMode = DeveloperBudgetConfiguration.onboardingMode
    @State private var confirmedMode: AppBudgetMode?

    var body: some View {
        if let confirmedMode {
            StartOnboardingFlowView(budgetMode: confirmedMode, onComplete: onComplete)
        } else {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        Text("Выберите модель бюджета")
                            .font(.largeTitle.bold())
                        Text("После подтверждения начнётся настройка. Приложение продолжит работать в выбранной модели без переключения.")
                            .foregroundStyle(.secondary)
                        ForEach(AppBudgetMode.allCases) { mode in
                            Button {
                                selectedMode = mode
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    Image(systemName: selectedMode == mode ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(AppTheme.accent)
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(mode.title).font(.headline)
                                        Text(mode.onboardingDescription)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AppTheme.panelBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selectedMode == mode ? .isSelected : [])
                        }
                    }
                    .padding()
                }
                .safeAreaInset(edge: .bottom) {
                    Button {
                        confirmedMode = selectedMode
                    } label: {
                        Text("Подтвердить и начать настройку")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.accent)
                    .padding()
                    .background(.thinMaterial)
                }
                .background(AppTheme.appBackground.ignoresSafeArea())
            }
        }
    }
}
