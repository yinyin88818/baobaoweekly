import Foundation
import CoreGraphics

/// The hours (0...23) the week grid folds into a thin strip. Stored in UserDefaults via @AppStorage.
enum FoldedHours {
    static let storageKey = "foldedHours"
    /// Nothing happens before 07:00 for most people, so fold 00:00–07:00 by default.
    static let defaultValue = encode(Set(0..<7))

    static func decode(_ s: String) -> Set<Int> {
        Set(s.split(separator: ",").compactMap { Int($0) }.filter { (0..<24).contains($0) })
    }

    static func encode(_ hours: Set<Int>) -> String {
        hours.sorted().map(String.init).joined(separator: ",")
    }

    /// Fold everything outside `start..<end`, e.g. (7, 24) → {0…6}.
    static func folded(showing start: Int, _ end: Int) -> Set<Int> {
        Set(0..<24).subtracting(start..<end)
    }

    /// The span from the first to the last visible hour, as (start, end): {0…6} → (7, 24).
    static func visibleBounds(_ folded: Set<Int>) -> (start: Int, end: Int) {
        let visible = (0..<24).filter { !folded.contains($0) }
        guard let first = visible.first, let last = visible.last else { return (0, 24) }
        return (first, last + 1)
    }

    /// Consecutive runs of hours, e.g. {0…6, 22, 23} → [0..<7, 22..<24].
    static func runs(_ hours: Set<Int>) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var h = 0
        while h < 24 {
            guard hours.contains(h) else { h += 1; continue }
            var e = h + 1
            while e < 24, hours.contains(e) { e += 1 }
            out.append(h..<e)
            h = e
        }
        return out
    }

    /// "07:00–24:00" for the hours that stay visible.
    static func visibleText(_ folded: Set<Int>) -> String {
        runs(Set(0..<24).subtracting(folded)).map(rangeText).joined(separator: "、")
    }

    static func rangeText(_ r: Range<Int>) -> String {
        String(format: "%02d:00–%02d:00", r.lowerBound, r.upperBound)
    }
}

/// Where each half-hour slot sits in the week grid once folded hours are collapsed into strips.
struct GridLayout: Equatable {
    static let foldHeight: CGFloat = 26

    struct Fold: Equatable {
        let hours: Range<Int>
        let y: CGFloat
        var slots: Range<Int> { (hours.lowerBound * 2)..<(hours.upperBound * 2) }
    }

    let rowHeight: CGFloat
    let folded: Set<Int>
    /// Top of each slot (0...47); folded slots share their strip's y.
    let slotTop: [CGFloat]
    let folds: [Fold]
    let totalHeight: CGFloat

    init(rowHeight: CGFloat, folded: Set<Int>) {
        self.rowHeight = rowHeight
        self.folded = folded
        var tops = [CGFloat](repeating: 0, count: Cal.slotsPerDay)
        var folds: [Fold] = []
        var y: CGFloat = 0
        var h = 0
        while h < 24 {
            if folded.contains(h) {
                var e = h + 1
                while e < 24, folded.contains(e) { e += 1 }
                folds.append(Fold(hours: h..<e, y: y))
                for s in (h * 2)..<(e * 2) { tops[s] = y }
                y += Self.foldHeight
                h = e
            } else {
                tops[h * 2] = y
                tops[h * 2 + 1] = y + rowHeight
                y += rowHeight * 2
                h += 1
            }
        }
        self.slotTop = tops
        self.folds = folds
        self.totalHeight = y
    }

    func isVisible(_ slot: Int) -> Bool { !folded.contains(slot / 2) }

    /// The slot under `y`, or nil on a fold strip / outside the grid.
    func slot(atY y: CGFloat) -> Int? {
        guard y >= 0, y < totalHeight else { return nil }
        for s in 0..<Cal.slotsPerDay where isVisible(s) {
            if y >= slotTop[s] && y < slotTop[s] + rowHeight { return s }
        }
        return nil
    }

    /// Splits a run of slots into the pieces that are on screen.
    func visibleRuns(start: Int, count: Int) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var s = start
        let end = start + count
        while s < end {
            guard isVisible(s) else { s += 1; continue }
            var e = s + 1
            while e < end, isVisible(e) { e += 1 }
            out.append(s..<e)
            s = e
        }
        return out
    }

    /// y of the line between slot `s - 1` and slot `s` (s may be 48), for hour labels.
    func boundaryY(_ s: Int) -> CGFloat {
        s < Cal.slotsPerDay ? slotTop[s] : totalHeight
    }
}
