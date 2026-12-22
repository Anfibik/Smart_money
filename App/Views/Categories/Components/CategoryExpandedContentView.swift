import SwiftUI

struct CategoryExpandedContentView: View {
    let category: CategoryAllocation
    let currencyCode: String
    let showsAddSubcategoryButton: Bool
    let canAddSubcategory: Bool
    let onSubcategoryTap: (SubcategoryAllocation) -> Void
    let orderedCardIDs: [UUID]
    let onMoveCard: ((UUID, UUID) async -> Bool)?
    let onAddTap: () -> Void

    @State private var reorder = CardReorderSession()
    @State private var cardFrames: [UUID: CGRect] = [:]
    @State private var dragTranslation: CGSize = .zero
    @State private var landingFinished = false
    @State private var persistenceFinished = false
    @State private var orderAcknowledged = false
    @State private var landingToken: UUID?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.categoryDisplayMode) private var displayMode
    @ScaledMetric(relativeTo: .caption) private var minimumCardHeight = CategoryCardLayout.minimumHeight
    @ScaledMetric(relativeTo: .title2) private var addIconSize: CGFloat = 22

    private var layout: CategoryCardLayout { CategoryCardLayout(for: dynamicTypeSize, mode: displayMode) }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: layout.spacing), count: layout.columnCount)
    }

    var body: some View {
        LazyVGrid(columns: gridColumns, spacing: layout.spacing) {
            ForEach(visibleCards) { subcategory in
                if onMoveCard == nil {
                    card(subcategory)
                        .onTapGesture { onSubcategoryTap(subcategory) }
                        .accessibilityHint(AppLocalization.text("View monthly transactions"))
                } else {
                    movableCard(subcategory)
                }
            }

            if showsAddSubcategoryButton {
                addCardButton
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .padding(.top, 6)
        .coordinateSpace(name: category.id)
        .onPreferenceChange(CardReorderFramesKey.self) { cardFrames = $0 }
        .overlay(alignment: .topLeading) {
            if let draggedCardID = reorder.cardID,
               let subcategory = category.subcategoryAllocations.first(where: { $0.id == draggedCardID }) {
                card(subcategory)
                    .frame(width: reorder.origin.width, height: reorder.origin.height)
                    .scaleEffect(reorder.phase == .dragging ? 1.04 : 1)
                    .shadow(color: .black.opacity(0.3),
                            radius: reorder.phase == .dragging ? 10 : 0,
                            y: reorder.phase == .dragging ? 5 : 0)
                    .offset(x: reorder.origin.minX + dragTranslation.width,
                            y: reorder.origin.minY + dragTranslation.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onDisappear { resetDrag() }
        .onChange(of: dynamicTypeSize) { _, _ in resetDrag() }
        .onChange(of: displayMode) { _, _ in resetDrag() }
        .onChange(of: orderedCardIDs) { _, ids in
            guard reorder.isActive else { return }
            let visibleIDs = Set(category.subcategoryAllocations.filter(\.isVisible).map(\.id))
            let order = ids.filter { visibleIDs.contains($0) }
            // A successful save acknowledges the preview; it must not dismiss
            // the floating card before its landing animation completes.
            if order != reorder.originalOrder && order != reorder.previewOrder {
                resetDrag()
            } else if reorder.phase == .settling && order == reorder.previewOrder {
                orderAcknowledged = true
                completeDropIfReady()
            }
        }
        .onChange(of: category.subcategoryAllocations.filter(\.isVisible).map(\.id)) { _, ids in
            if reorder.isActive && Set(ids) != Set(reorder.originalOrder) { resetDrag() }
        }
    }

    private func movableCard(_ subcategory: SubcategoryAllocation) -> some View {
        card(subcategory)
            .opacity(reorder.cardID == subcategory.id ? 0.15 : 1)
            .overlay {
                if reorder.cardID == subcategory.id {
                    RoundedRectangle(cornerRadius: layout.cornerRadius)
                        .strokeBorder(AppTheme.accent, style: StrokeStyle(
                            lineWidth: 1.5 * layout.scale, dash: [5 * layout.scale, 3 * layout.scale]))
                }
            }
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: CardReorderFramesKey.self,
                        value: [subcategory.id: geometry.frame(in: .named(category.id))]
                    )
                }
            }
            .overlay {
                CardTouchSurface(
                    onTap: { if !reorder.isActive { onSubcategoryTap(subcategory) } },
                    onBegin: { beginDrag(id: subcategory.id) },
                    onMove: { updateDrag(translation: $0) },
                    onEnd: { finishDrag(cancelled: $0) },
                    accessibilityIdentifier: "category.card.\(subcategory.id.uuidString)"
                )
                .accessibilityHidden(true)
            }
            .accessibilityHint(AppLocalization.text("Touch and hold, then drag to reorder within the category"))
    }

    private var addCardButton: some View {
        Button(action: onAddTap) {
            ZStack {
                RoundedRectangle(cornerRadius: layout.cornerRadius)
                    .fill(canAddSubcategory ? AppTheme.cardBackground : AppTheme.disabledCardBackground)
                Image(systemName: "plus")
                    .font(.system(size: addIconSize * layout.scale, weight: .semibold))
                    .foregroundStyle(canAddSubcategory ? AppTheme.accent : .secondary)
            }
            .frame(maxWidth: .infinity, minHeight: minimumCardHeight * layout.scale)
        }
        .buttonStyle(.plain)
        .disabled(!canAddSubcategory || reorder.isActive)
    }

    private func card(_ subcategory: SubcategoryAllocation) -> some View {
        SubcategoryCardView(
            subcategory: subcategory,
            currencyCode: subcategory.balanceCurrencyCode ?? currencyCode,
            amountStatus: CardAmountIndicator.status(for: subcategory, in: category),
            onTap: { if !reorder.isActive { onSubcategoryTap(subcategory) } }
        )
    }

    private func beginDrag(id: UUID) -> Bool {
        let ids = visibleCards.map(\.id)
        guard reorder.begin(cardID: id, order: ids, frames: cardFrames) else { return false }
        dragTranslation = .zero
        return true
    }

    private func updateDrag(translation: CGSize) {
        guard reorder.phase == .dragging else { return }
        dragTranslation = translation
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            reorder.update(translation: translation)
        }
    }

    private func finishDrag(cancelled: Bool) {
        guard reorder.phase == .dragging, let token = reorder.token else { return }
        var settled = reorder
        let move = settled.finish(translation: dragTranslation, cancelled: cancelled)
        persistenceFinished = move == nil
        orderAcknowledged = move == nil
        animateLanding(settled, token: token)
        if let move, let onMoveCard {
            Task { @MainActor in
                let saved = await onMoveCard(move.cardID, move.targetID)
                guard reorder.token == token else { return }
                persistenceFinished = true
                if saved {
                    completeDropIfReady()
                } else {
                    orderAcknowledged = true
                    var rolledBack = reorder
                    rolledBack.rollback()
                    animateLanding(rolledBack, token: token)
                }
            }
        }
    }

    private func animateLanding(_ settled: CardReorderSession, token: UUID) {
        let animationToken = UUID()
        landingToken = animationToken
        landingFinished = false
        withAnimation(.spring(response: 0.3, dampingFraction: 0.88), completionCriteria: .removed) {
            reorder = settled
            dragTranslation = CGSize(
                width: settled.landingFrame.minX - settled.origin.minX,
                height: settled.landingFrame.minY - settled.origin.minY
            )
        } completion: {
            guard reorder.token == token, landingToken == animationToken else { return }
            landingFinished = true
            completeDropIfReady()
        }
    }

    private func completeDropIfReady() {
        if landingFinished && persistenceFinished && orderAcknowledged { resetDrag() }
    }

    private func resetDrag() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            reorder.reset()
            dragTranslation = .zero
            landingFinished = false
            persistenceFinished = false
            orderAcknowledged = false
            landingToken = nil
        }
    }

    private var visibleCards: [SubcategoryAllocation] {
        let positions = Dictionary(uniqueKeysWithValues: displayOrder.enumerated().map { ($0.element, $0.offset) })
        return category.subcategoryAllocations.filter(\.isVisible).sorted {
            (positions[$0.id] ?? Int.max) < (positions[$1.id] ?? Int.max)
        }
    }

    private var displayOrder: [UUID] { reorder.isActive ? reorder.previewOrder : orderedCardIDs }
}

private struct CardReorderFramesKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
