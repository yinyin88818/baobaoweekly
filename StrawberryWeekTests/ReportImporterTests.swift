import XCTest
import SwiftData
@testable import StrawberryWeek

/// Moving data between installs: what the report page exports must import back unchanged.
final class ReportImporterTests: XCTestCase {
    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Cal.dayStart(Cal.calendar.date(from: DateComponents(year: y, month: m, day: d))!)
    }

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(for: PlanCategory.self, PlanBlock.self, DiaryEntry.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return ModelContext(container)
    }

    /// The old install: two default categories, one custom one, tricky text and a 未分类 note.
    private func makeSource() throws -> ModelContext {
        let ctx = try makeContext()
        let work = PlanCategory(name: "工作", colorHex: "E3D3F7", textHex: "5E3F8C", sortOrder: 0)
        let sport = PlanCategory(name: "运动", colorHex: "BFE8CF", textHex: "2F6B4A", sortOrder: 1)
        let piano = PlanCategory(name: "钢琴", colorHex: "C9F0EC", textHex: "2C6B66", sortOrder: 2)
        [work, sport, piano].forEach(ctx.insert)
        BlockStore.apply(ctx, day: date(2026, 10, 8), slots: 27..<35, categoryUID: work.uid, text: "改 bug, \"紧急\"")
        BlockStore.apply(ctx, day: date(2026, 10, 8), slots: 46..<48, categoryUID: sport.uid, text: "夜跑")  // ends 24:00
        BlockStore.apply(ctx, day: date(2026, 3, 1), slots: 14..<16, categoryUID: piano.uid, text: "")
        ctx.insert(PlanBlock(dayStart: date(2026, 10, 9), slot: 40, categoryUID: nil, text: "旧类别备注"))
        ctx.insert(DiaryEntry(dayStart: date(2026, 10, 8), moodRaw: Mood.happy.rawValue, text: "第一行, 有逗号\n第二行 \"引号\""))
        ctx.insert(DiaryEntry(dayStart: date(2026, 11, 2), moodRaw: Mood.tired.rawValue, text: ""))
        try ctx.save()
        return ctx
    }

    /// The year's 汇总 / 每日 / 明细 CSVs, exactly as 全部导出 writes them.
    private func exportYear(_ ctx: ModelContext) throws -> [String] {
        let ex = ReportExporter(period: .make(.year, containing: date(2026, 6, 1)),
                                categories: try ctx.fetch(FetchDescriptor<PlanCategory>()),
                                blocks: try ctx.fetch(FetchDescriptor<PlanBlock>()),
                                diaries: try ctx.fetch(FetchDescriptor<DiaryEntry>()))
        return CSVKind.allCases.map(ex.csv)
    }

    /// "2026-10-08 27" -> "工作|改 bug, \"紧急\"" (category name or 未分类, then text).
    private func blockMap(_ ctx: ModelContext) throws -> [String: String] {
        let names = Dictionary(uniqueKeysWithValues: try ctx.fetch(FetchDescriptor<PlanCategory>()).map { ($0.uid, $0.name) })
        var out: [String: String] = [:]
        for b in try ctx.fetch(FetchDescriptor<PlanBlock>()) {
            out["\(Cal.isoDate(b.dayStart)) \(b.slot)"] = "\(b.categoryUID.flatMap { names[$0] } ?? "未分类")|\(b.text)"
        }
        return out
    }

    private func diaryMap(_ ctx: ModelContext) throws -> [String: String] {
        Dictionary(uniqueKeysWithValues: try ctx.fetch(FetchDescriptor<DiaryEntry>())
            .map { (Cal.isoDate($0.dayStart), "\($0.moodRaw)|\($0.text)") })
    }

    /// A fresh install has only the five default categories.
    private func makeFreshInstall() throws -> ModelContext {
        let ctx = try makeContext()
        for (i, d) in Palette.defaultCategories.enumerated() {
            ctx.insert(PlanCategory(name: d.name, colorHex: d.fill, textHex: d.text, sortOrder: i))
        }
        try ctx.save()
        return ctx
    }

    func testExportThenImportRestoresEverything() throws {
        let source = try makeSource()
        let target = try makeFreshInstall()
        let result = ReportImporter.importFiles(try exportYear(source), into: target)

        XCTAssertEqual(try blockMap(target), try blockMap(source))
        XCTAssertEqual(try diaryMap(target), try diaryMap(source))
        XCTAssertEqual(result.blockSlots, 8 + 2 + 2 + 1)
        XCTAssertEqual(result.diaries, 2)
        XCTAssertEqual(result.newCategories, ["钢琴"])       // 工作 / 运动 already exist
        XCTAssertEqual(result.unreadableFiles, 0)
        let piano = try target.fetch(FetchDescriptor<PlanCategory>()).first { $0.name == "钢琴" }
        XCTAssertEqual(piano?.sortOrder, 5)                   // after the five defaults
    }

    func testImportingTwiceChangesNothing() throws {
        let files = try exportYear(try makeSource())
        let target = try makeFreshInstall()
        _ = ReportImporter.importFiles(files, into: target)
        let blocks = try blockMap(target), diaries = try diaryMap(target)
        let again = ReportImporter.importFiles(files, into: target)
        XCTAssertEqual(try blockMap(target), blocks)
        XCTAssertEqual(try diaryMap(target), diaries)
        XCTAssertEqual(again.newCategories, [])
        XCTAssertEqual(try target.fetchCount(FetchDescriptor<PlanCategory>()), 6)
    }

    func testImportReplacesOverlapsAndKeepsTheRest() throws {
        let target = try makeFreshInstall()
        let rest = try target.fetch(FetchDescriptor<PlanCategory>()).first { $0.name == "休息" }!
        BlockStore.apply(target, day: date(2026, 10, 8), slots: 26..<28, categoryUID: rest.uid, text: "新手机上写的")
        _ = ReportImporter.importFiles(try exportYear(try makeSource()), into: target)
        let map = try blockMap(target)
        XCTAssertEqual(map["2026-10-08 26"], "休息|新手机上写的")    // not covered by the import
        XCTAssertEqual(map["2026-10-08 27"], "工作|改 bug, \"紧急\"") // replaced
    }

    func testOnlyDetailFileStillImportsBlocks() throws {
        let files = try exportYear(try makeSource())
        let detail = files.filter { ReportImporter.kind(of: ReportImporter.parse($0)) == .detail }
        XCTAssertEqual(detail.count, 1)
        let result = ReportImporter.importFiles(detail + ["随便的文字,不是导出文件"], into: try makeFreshInstall())
        XCTAssertEqual(result.blockSlots, 13)
        XCTAssertEqual(result.diaries, 0)
        XCTAssertEqual(result.unreadableFiles, 1)
    }

    func testParser() {
        XCTAssertEqual(ReportImporter.parse("\u{FEFF}a,b\r\n1,\"x,\"\"y\"\"\nz\"\r\n"), [["a", "b"], ["1", "x,\"y\"\nz"]])
        XCTAssertEqual(ReportImporter.parse("a,,c\n"), [["a", "", "c"]])
        XCTAssertEqual(ReportImporter.slot("07:30"), 15)
        XCTAssertEqual(ReportImporter.slot("24:00"), 48)
        XCTAssertNil(ReportImporter.slot("7:15"))
        XCTAssertEqual(ReportImporter.date("2026-10-05"), date(2026, 10, 5))
        XCTAssertNil(ReportImporter.date("昨天"))
    }

    func testDecodesExcelResavedFiles() {
        let s = "日期,星期,心情,日记\n"
        XCTAssertEqual(ReportImporter.decode(Data(s.utf8)), s)
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        XCTAssertEqual(ReportImporter.decode(s.data(using: String.Encoding(rawValue: gb))!), s)
    }
}
