import SwiftUI

/// The 7 × 48 grid content (rendered inside PaintScrollView). Folded hours collapse into thin strips.
struct WeekGridView: View {
    static let rowHeight: CGFloat = 32
    static let timeColumnWidth: CGFloat = 40
    static let topPadding: CGFloat = 8
    static let diaryRowHeight: CGFloat = 62
    static func contentHeight(_ layout: GridLayout) -> CGFloat {
        layout.totalHeight + topPadding + 12 + diaryRowHeight
    }

    let layout: GridLayout
    let segments: [GridSegment]
    let styles: [UUID: CategoryStyle]
    let todayIndex: Int?
    let paintMode: Bool
    /// One per day: the diary's mood face ("📖" if no mood), or nil when that day has no diary yet.
    let diaryFaces: [String?]
    var onTap: (_ day: Int, _ slot: Int) -> Void
    var onPaint: (_ day: Int, _ slot: Int) -> Void
    var onOpenDiary: (_ day: Int) -> Void

    @State private var lastPainted: Cell?
    private struct Cell: Equatable { let c: Int; let r: Int }

    private var rowH: CGFloat { Self.rowHeight }

    /// A segment, or the on-screen piece of one that a fold cuts through.
    private struct Piece: Identifiable {
        let segment: GridSegment
        let slots: Range<Int>
        var id: String { "\(segment.id)-\(slots.lowerBound)" }
    }

    private var pieces: [Piece] {
        segments.flatMap { seg in
            layout.visibleRuns(start: seg.start, count: seg.count).map { Piece(segment: seg, slots: $0) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            grid
            diaryRow
        }
    }

    private var grid: some View {
        HStack(alignment: .top, spacing: 0) {
            timeColumn
                .frame(width: Self.timeColumnWidth, height: layout.totalHeight)
            GeometryReader { geo in
                let colW = geo.size.width / 7
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in
                        for c in 0..<7 {
                            for r in 0..<48 where layout.isVisible(r) {
                                let rect = cellRect(col: c, row: r, count: 1, colW: colW)
                                ctx.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(.white))
                            }
                        }
                    }
                    if let t = todayIndex {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Theme.accent.opacity(0.07))
                            .frame(width: colW, height: layout.totalHeight)
                            .offset(x: CGFloat(t) * colW)
                            .allowsHitTesting(false)
                    }
                    ForEach(layout.folds, id: \.hours) { fold in
                        foldStrip(fold, width: geo.size.width)
                    }
                    ForEach(pieces) { p in
                        let rect = cellRect(col: p.segment.dayIndex, row: p.slots.lowerBound, count: p.slots.count, colW: colW)
                        SegmentCell(segment: p.segment, style: style(for: p.segment), height: rect.height)
                            .frame(width: rect.width, height: rect.height)
                            .offset(x: rect.minX, y: rect.minY)
                    }
                    if let t = todayIndex { nowLine(colW: colW, todayIndex: t) }
                }
                .frame(width: geo.size.width, height: layout.totalHeight, alignment: .topLeading)
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { v in
                    guard let cell = cell(at: v.location, colW: colW) else { return }
                    onTap(cell.c, cell.r)
                }, including: paintMode ? .none : .all)
                .gesture(paintGesture(colW: colW), including: paintMode ? .all : .none)
            }
            .frame(height: layout.totalHeight)
            .padding(.trailing, 6)
        }
        .padding(.top, Self.topPadding)
    }

    /// The thin strip standing in for folded hours, e.g. "00:00–07:00 已折叠".
    private func foldStrip(_ fold: GridLayout.Fold, width: CGFloat) -> some View {
        let hasPlans = segments.contains { $0.start < fold.slots.upperBound && $0.end > fold.slots.lowerBound }
        return HStack(spacing: 5) {
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold))
            Text("\(FoldedHours.rangeText(fold.hours)) 已折叠")
            if hasPlans {
                Text("· 有计划").foregroundStyle(Theme.title)
            }
        }
        .font(Theme.rounded(10.5, .semibold))
        .foregroundStyle(Theme.secondary)
        .frame(width: width - 3, height: GridLayout.foldHeight - 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.softPink.opacity(0.7)))
        .offset(x: 1.5, y: fold.y + 3)
        .allowsHitTesting(false)
    }

    /// Under 24:00: one button per day to write or read that day's diary.
    private var diaryRow: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.timeColumnWidth)
            ForEach(0..<7, id: \.self) { i in
                let face = i < diaryFaces.count ? diaryFaces[i] : nil
                Button { onOpenDiary(i) } label: {
                    VStack(spacing: 2) {
                        if let face {
                            Text(face).font(.system(size: 18))
                        } else {
                            Image(systemName: "square.and.pencil")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        Text(face == nil ? "写日记" : "看日记")
                            .font(Theme.rounded(9.5, .semibold))
                            .foregroundStyle(face == nil ? Theme.secondary : Theme.title)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(face == nil ? Color.white : Theme.softPink))
                    .padding(.horizontal, 1.5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(face == nil ? "写" : "看")周\(Cal.weekdaySymbols[i])的日记")
            }
        }
        .padding(.trailing, 6)
        .padding(.top, 14)
        .frame(height: Self.diaryRowHeight, alignment: .top)
    }

    private func style(for seg: GridSegment) -> CategoryStyle {
        if let uid = seg.categoryUID, let s = styles[uid] { return s }
        return .free
    }

    private var timeColumn: some View {
        ZStack(alignment: .topTrailing) {
            // A label sits on top of each visible hour, plus 24:00 under the last one if it's visible.
            ForEach(0..<25, id: \.self) { h in
                if h < 24 ? !layout.folded.contains(h) : !layout.folded.contains(23) {
                    Text(String(format: "%02d:00", h))
                        .font(Theme.rounded(9.5, .medium))
                        .foregroundStyle(h >= 7 && h <= 23 ? Theme.secondary : Theme.secondary.opacity(0.6))
                        .monospacedDigit()
                        .padding(.trailing, 5)
                        .offset(y: layout.boundaryY(h * 2) - 6)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    private func cellRect(col: Int, row: Int, count: Int, colW: CGFloat) -> CGRect {
        let endRow = row + count - 1
        let top: CGFloat = row % 2 == 0 ? 2.5 : 0.75
        let bottom: CGFloat = endRow % 2 == 0 ? 0.75 : 2.5
        let x = CGFloat(col) * colW + 1.5
        let y = layout.slotTop[row] + top
        return CGRect(x: x, y: y, width: colW - 3, height: CGFloat(count) * rowH - top - bottom)
    }

    /// The cell under `p`, or nil on a fold strip.
    private func cell(at p: CGPoint, colW: CGFloat) -> Cell? {
        let c = min(6, max(0, Int(p.x / colW)))
        let y = min(max(p.y, 0), layout.totalHeight - 1)
        guard let r = layout.slot(atY: y) else { return nil }
        return Cell(c: c, r: r)
    }

    private func paintGesture(colW: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard let cur = cell(at: v.location, colW: colW), cur != lastPainted else { return }
                if let last = lastPainted {
                    // fill in any cells skipped by a fast drag (but never folded ones)
                    let steps = max(abs(cur.c - last.c), abs(cur.r - last.r))
                    for i in 1...steps {
                        let t = Double(i) / Double(steps)
                        let c = last.c + Int((Double(cur.c - last.c) * t).rounded())
                        let r = last.r + Int((Double(cur.r - last.r) * t).rounded())
                        if layout.isVisible(r) { onPaint(c, r) }
                    }
                } else {
                    onPaint(cur.c, cur.r)
                }
                lastPainted = cur
            }
            .onEnded { _ in lastPainted = nil }
    }

    @ViewBuilder
    private func nowLine(colW: CGFloat, todayIndex: Int) -> some View {
        let comps = Cal.calendar.dateComponents([.hour, .minute], from: Date())
        let minutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let slot = min(Cal.slotsPerDay - 1, minutes / 30)
        // Hidden while the current time is inside a folded hour.
        if layout.isVisible(slot) {
            let y = layout.slotTop[slot] + CGFloat(minutes % 30) / 30 * rowH
            HStack(spacing: 0) {
                Circle().fill(Theme.title).frame(width: 7, height: 7)
                Rectangle().fill(Theme.title).frame(height: 1.5)
            }
            .frame(width: colW + 3)
            .offset(x: CGFloat(todayIndex) * colW - 3, y: y - 3.5)
            .allowsHitTesting(false)
        }
    }
}

private struct SegmentCell: View {
    let segment: GridSegment
    let style: CategoryStyle
    let height: CGFloat

    var body: some View {
        let label = segment.text.isEmpty ? (segment.count >= 2 ? style.name : "") : segment.text
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(style.fill)
            .overlay(alignment: .topLeading) {
                if !label.isEmpty {
                    Text(label)
                        .font(Theme.rounded(10, .semibold))
                        .foregroundStyle(style.text.opacity(segment.text.isEmpty ? 0.55 : 1))
                        .lineLimit(max(1, Int((height - 4) / 12.5)))
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 3)
                        .padding(.top, 3)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
