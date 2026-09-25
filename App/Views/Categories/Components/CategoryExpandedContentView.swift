import SwiftUI

struct CategoryExpandedContentView: View {
    let category: CategoryAllocation
    let currencyCode: String
    let showsAddSubcategoryButton: Bool
    let canAddSubcategory: Bool
    let onSubcategoryTap: (SubcategoryAllocation) -> Void
    let orderedCardIDs: [UUID]
    let onMoveCard: (UUID, UUID) -> Void
    let onAddTap: () -> Void

    @State private var draggedCardID: UUID?
    @State private var previewOrder: [UUID] = []
    @State private var originalOrder: [UUID] = []
    @State private var cardFrames: [UUID: CGRect] = [:]
    @State private var dragSlots: [CGRect] = []
    @State private var dragOrigin: CGRect = .zero
    @State private var dragTranslation: CGSize = .zero

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        LazyVGrid(columns: gridColumns, spacing: 8) {
            ForEach(visibleCards) { subcategory in
                card(subcategory)
                .opacity(draggedCardID == subcategory.id ? 0.15 : 1)
                .overlay {
                    if draggedCardID == subcategory.id {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(AppTheme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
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
                        onTap: { onSubcategoryTap(subcategory) },
                        onBegin: { beginDrag(id: subcategory.id) },
                        onMove: { updateDrag(translation: $0) },
                        onEnd: { finishDrag(cancelled: $0) }
                    )
                    .accessibilityHidden(true)
                }
                .accessibilityHint("Удерживайте и перетащите для изменения порядка в категории")
            }

            if showsAddSubcategoryButton {
                Button(action: onAddTap) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(canAddSubcategory ? AppTheme.cardBackground : AppTheme.disabledCardBackground)
                        Image(systemName: "plus")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(canAddSubcategory ? AppTheme.accent : .secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 96)
                }
                .buttonStyle(.plain)
                .disabled(!canAddSubcategory)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .padding(.top, 6)
        .coordinateSpace(name: category.id)
        .onPreferenceChange(CardReorderFramesKey.self) { cardFrames = $0 }
        .overlay(alignment: .topLeading) {
            if let draggedCardID,
               let subcategory = category.subcategoryAllocations.first(where: { $0.id == draggedCardID }) {
                card(subcategory)
                    .frame(width: dragOrigin.width, height: dragOrigin.height)
                    .scaleEffect(1.04)
                    .shadow(color: .black.opacity(0.3), radius: 10, y: 5)
                    .offset(x: dragOrigin.minX + dragTranslation.width,
                            y: dragOrigin.minY + dragTranslation.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onDisappear { resetDrag() }
        .onChange(of: orderedCardIDs) { _, _ in resetDrag() }
        .animation(.easeInOut(duration: 0.22), value: orderedCardIDs)
    }

    private func card(_ subcategory: SubcategoryAllocation) -> some View {
        SubcategoryCardView(
            subcategory: subcategory,
            currencyCode: subcategory.balanceCurrencyCode ?? currencyCode,
            amountStatus: CardAmountIndicator.status(for: subcategory, in: category),
            onTap: { if draggedCardID == nil { onSubcategoryTap(subcategory) } }
        )
    }

    private func beginDrag(id: UUID) {
        let ids = visibleCards.map(\.id)
        guard let frame = cardFrames[id], ids.allSatisfy({ cardFrames[$0] != nil }) else { return }
        originalOrder = ids
        previewOrder = ids
        dragSlots = ids.compactMap { cardFrames[$0] }
        dragOrigin = frame
        draggedCardID = id
    }

    private var draggedCenter: CGPoint {
        CGPoint(x: dragOrigin.midX + dragTranslation.width, y: dragOrigin.midY + dragTranslation.height)
    }

    private func updateDrag(translation: CGSize) {
        guard let id = draggedCardID else { return }
        dragTranslation = translation
        guard let destination = dragSlots.firstIndex(where: { $0.contains(draggedCenter) }),
              let source = previewOrder.firstIndex(of: id), source != destination else { return }
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            previewOrder.remove(at: source)
            previewOrder.insert(id, at: destination)
        }
    }

    private func finishDrag(cancelled: Bool) {
        defer { resetDrag() }
        guard !cancelled, let id = draggedCardID,
              dragSlots.contains(where: { $0.insetBy(dx: -4, dy: -4).contains(draggedCenter) }),
              let destination = previewOrder.firstIndex(of: id),
              originalOrder.indices.contains(destination), originalOrder[destination] != id else { return }
        onMoveCard(id, originalOrder[destination])
    }

    private func resetDrag() {
        draggedCardID = nil
        previewOrder = []
        originalOrder = []
        dragSlots = []
        dragTranslation = .zero
    }

    private var visibleCards: [SubcategoryAllocation] {
        category.subcategoryAllocations.filter(\.isVisible).sorted {
            (displayOrder.firstIndex(of: $0.id) ?? Int.max)
                < (displayOrder.firstIndex(of: $1.id) ?? Int.max)
        }
    }

    private var displayOrder: [UUID] { draggedCardID == nil ? orderedCardIDs : previewOrder }
}

private struct CardReorderFramesKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
