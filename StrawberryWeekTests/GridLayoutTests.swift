import XCTest
@testable import StrawberryWeek

/// Folding hours out of the week grid: where slots land, what taps hit, and how segments split.
final class GridLayoutTests: XCTestCase {
    private let row: CGFloat = 32
    private let fold = GridLayout.foldHeight

    func testNothingFoldedIsTheFullDay() {
        let l = GridLayout(rowHeight: row, folded: [])
        XCTAssertEqual(l.totalHeight, row * 48)
        XCTAssertEqual(l.slotTop[14], row * 14)
        XCTAssertTrue(l.folds.isEmpty)
    }

    func testDefaultFoldsMidnightToSeven() {
        let l = GridLayout(rowHeight: row, folded: FoldedHours.decode(FoldedHours.defaultValue))
        XCTAssertEqual(l.folds.map(\.hours), [0..<7])
        XCTAssertEqual(l.slotTop[14], fold)                  // 07:00 sits right under the strip
        XCTAssertEqual(l.totalHeight, fold + row * 34)       // 17 visible hours
        XCTAssertFalse(l.isVisible(13))
        XCTAssertTrue(l.isVisible(14))
    }

    func testTapsMapToSlotsAndStripsMapToNothing() {
        let l = GridLayout(rowHeight: row, folded: Set(0..<7))
        XCTAssertNil(l.slot(atY: 5))                         // on the strip
        XCTAssertEqual(l.slot(atY: fold + 1), 14)
        XCTAssertEqual(l.slot(atY: fold + row + 1), 15)
        XCTAssertEqual(l.slot(atY: l.totalHeight - 1), 47)
        XCTAssertNil(l.slot(atY: l.totalHeight))
    }

    func testSegmentAcrossAFoldIsSplit() {
        let l = GridLayout(rowHeight: row, folded: [12])     // fold 12:00–13:00
        // 11:00–14:00 = slots 22..<28 → 22..<24 and 26..<28 stay on screen
        XCTAssertEqual(l.visibleRuns(start: 22, count: 6), [22..<24, 26..<28])
        XCTAssertEqual(l.visibleRuns(start: 24, count: 2), [])
    }

    func testSeparateFoldsAndVisibleText() {
        let hours: Set<Int> = [0, 1, 2, 3, 4, 5, 6, 22, 23]
        XCTAssertEqual(FoldedHours.runs(hours), [0..<7, 22..<24])
        XCTAssertEqual(FoldedHours.visibleText(hours), "07:00–22:00")
        XCTAssertEqual(FoldedHours.visibleText([12]), "00:00–12:00、13:00–24:00")
        let l = GridLayout(rowHeight: row, folded: hours)
        XCTAssertEqual(l.folds.count, 2)
        XCTAssertEqual(l.totalHeight, fold * 2 + row * 30)
    }

    func testRangeSliderMapsToFoldedHours() {
        XCTAssertEqual(FoldedHours.folded(showing: 7, 24), Set(0..<7))
        XCTAssertEqual(FoldedHours.folded(showing: 0, 24), [])
        XCTAssertEqual(FoldedHours.folded(showing: 9, 17), Set(0..<9).union(17..<24))
        XCTAssertTrue(FoldedHours.visibleBounds(Set(0..<7)) == (7, 24))
        XCTAssertTrue(FoldedHours.visibleBounds([]) == (0, 24))
        XCTAssertTrue(FoldedHours.visibleBounds(FoldedHours.folded(showing: 6, 23)) == (6, 23))
    }

    func testEncodingRoundTripsAndIgnoresJunk() {
        XCTAssertEqual(FoldedHours.decode(FoldedHours.encode([0, 6, 23])), [0, 6, 23])
        XCTAssertEqual(FoldedHours.decode("3,x,24,-1,5"), [3, 5])
        XCTAssertEqual(FoldedHours.decode(""), [])
    }
}
