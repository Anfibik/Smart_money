import Foundation
import CoreGraphics

struct CardReorderSession {
    enum Phase { case idle, dragging, settling }
    struct Move: Equatable {
        let cardID: UUID
        let targetID: UUID
    }
    private struct Slot {
        let index: Int
        let frame: CGRect
    }

    private(set) var token: UUID?
    private(set) var phase = Phase.idle
    private(set) var cardID: UUID?
    private(set) var originalOrder: [UUID] = []
    private(set) var previewOrder: [UUID] = []
    private(set) var origin = CGRect.zero
    private(set) var landingFrame = CGRect.zero
    private var slots: [Slot] = []

    var isActive: Bool { phase != .idle }

    mutating func begin(cardID: UUID, order: [UUID], frames: [UUID: CGRect]) -> Bool {
        guard !isActive, order.contains(cardID), let frame = frames[cardID],
              Self.isUsable(frame) else { return false }
        token = UUID()
        self.cardID = cardID
        originalOrder = order
        previewOrder = order
        origin = frame
        landingFrame = frame
        // Lazy grids need not measure offscreen cells. Keep real slot indices
        // rather than compressing the measured subset into a shorter order.
        slots = order.enumerated().compactMap { index, id in
            guard let frame = frames[id], Self.isUsable(frame) else { return nil }
            return Slot(index: index, frame: frame)
        }
        phase = .dragging
        return true
    }

    mutating func update(translation: CGSize) {
        guard phase == .dragging, let cardID,
              let slot = slots.first(where: { $0.frame.contains(center(for: translation)) }),
              let source = previewOrder.firstIndex(of: cardID), source != slot.index else { return }
        previewOrder.remove(at: source)
        previewOrder.insert(cardID, at: slot.index)
    }

    mutating func finish(translation: CGSize, cancelled: Bool) -> Move? {
        guard phase == .dragging, let cardID else { return nil }
        phase = .settling
        let isInside = slots.contains {
            $0.frame.insetBy(dx: -4, dy: -4).contains(center(for: translation))
        }
        if cancelled || !isInside {
            previewOrder = originalOrder
        }
        guard let destination = previewOrder.firstIndex(of: cardID) else {
            rollback()
            return nil
        }
        landingFrame = slots.first { $0.index == destination }?.frame ?? origin
        guard !cancelled, isInside, originalOrder[destination] != cardID else { return nil }
        return Move(cardID: cardID, targetID: originalOrder[destination])
    }

    mutating func rollback() {
        guard isActive else { return }
        previewOrder = originalOrder
        landingFrame = origin
        phase = .settling
    }

    mutating func reset() { self = CardReorderSession() }

    private func center(for translation: CGSize) -> CGPoint {
        CGPoint(x: origin.midX + translation.width, y: origin.midY + translation.height)
    }

    private static func isUsable(_ frame: CGRect) -> Bool {
        frame.minX.isFinite && frame.minY.isFinite
            && frame.width.isFinite && frame.height.isFinite
            && frame.width > 0 && frame.height > 0
    }
}
