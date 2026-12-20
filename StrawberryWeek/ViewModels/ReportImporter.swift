import Foundation
import SwiftData

/// Reads the CSVs the report page exports (汇总表 / 明细表 / 每日表) back into the store, so data can
/// move from one install of the app to another.
///
/// - 汇总表: the category list, in order. Missing categories are created (CSV has no colors, so the
///   default five keep theirs and new ones get a palette color).
/// - 明细表: every plan block. 未分类 rows come back as blocks with no category but their text.
/// - 每日表: mood + diary per day.
/// Imported data wins: slots and days it covers are replaced, everything else is left alone, so
/// importing the same files twice changes nothing.
enum ReportImporter {
    enum FileKind: Equatable { case summary, detail, daily, unknown }

    struct Result: Equatable {
        var blockSlots = 0
        var diaries = 0
        var newCategories: [String] = []
        var unreadableFiles = 0
        var isEmpty: Bool { blockSlots == 0 && diaries == 0 && newCategories.isEmpty }
    }

    // MARK: parsing

    /// RFC 4180: quoted fields may hold commas, quotes ("") and line breaks. Strips a leading BOM.
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var chars = Array(text.hasPrefix(CSV.bom) ? String(text.dropFirst()) : text)
        chars.append("\n")   // flush the last row
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { inQuotes = false }
                } else {
                    field.append(c)
                }
            } else if c == "\"" {
                inQuotes = true
            } else if c == "," {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r\n" || c == "\r" {   // Swift treats CRLF as one Character
                row.append(field); field = ""
                rows.append(row); row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        // A trailing newline leaves one empty row behind; drop rows that are just [""].
        return rows.filter { $0 != [""] }
    }

    static func kind(of rows: [[String]]) -> FileKind {
        guard let first = rows.first else { return .unknown }
        if first.first == "周期" { return .summary }
        if first.starts(with: ["日期", "星期", "开始", "结束"]) { return .detail }
        if first.starts(with: ["日期", "星期"]), first.contains("心情"), first.contains("日记") { return .daily }
        return .unknown
    }

    /// Exports are UTF-8; a file re-saved by Excel may come back as UTF-16 or GB18030.
    static func decode(_ data: Data) -> String? {
        if let s = String(data: data, encoding: .utf8) { return s }
        if let s = String(data: data, encoding: .utf16) { return s }
        let gb = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: gb))
    }

    // MARK: importing

    static func importFiles(_ texts: [String], into context: ModelContext) -> Result {
        var result = Result()
        let files = texts.map(parse)
        let kinds = files.map(kind(of:))
        result.unreadableFiles = kinds.filter { $0 == .unknown }.count
        var categories = Categories(context: context)

        // Categories first so blocks land on them in the right order.
        for (rows, k) in zip(files, kinds) where k == .summary { importSummary(rows, &categories) }
        for (rows, k) in zip(files, kinds) where k == .detail {
            result.blockSlots += importDetail(rows, &categories, context)
        }
        for (rows, k) in zip(files, kinds) where k == .daily { result.diaries += importDaily(rows, context) }

        result.newCategories = categories.created
        try? context.save()
        return result
    }

    private static func importSummary(_ rows: [[String]], _ categories: inout Categories) {
        guard let header = rows.firstIndex(where: { $0.first == "类别" }) else { return }
        for row in rows[(header + 1)...] {
            guard let name = row.first, !name.isEmpty, name != "已计划" else { break }
            _ = categories.uid(for: name)
        }
    }

    /// Returns the number of half-hour slots written.
    private static func importDetail(_ rows: [[String]], _ categories: inout Categories, _ context: ModelContext) -> Int {
        // day -> slot -> (category, text); later rows win, like they would in the grid.
        var plan: [Date: [Int: (UUID?, String)]] = [:]
        for row in rows.dropFirst() where row.count >= 6 {
            guard let day = date(row[0]), let s = slot(row[2]), let e = slot(row[3]), s < e else { continue }
            let name = row[5]
            let text = row.count > 6 ? row[6] : ""
            let uid: UUID? = name == ReportExporter.unclassified ? nil : categories.uid(for: name)
            if uid == nil && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            for x in s..<min(e, Cal.slotsPerDay) { plan[day, default: [:]][x] = (uid, text) }
        }
        var written = 0
        for (day, slots) in plan {
            for b in BlockStore.blocks(on: day, context) where slots[b.slot] != nil { context.delete(b) }
            for (s, v) in slots {
                context.insert(PlanBlock(dayStart: day, slot: s, categoryUID: v.0, text: v.1))
                written += 1
            }
        }
        return written
    }

    /// Returns the number of diaries written.
    private static func importDaily(_ rows: [[String]], _ context: ModelContext) -> Int {
        guard let header = rows.first, let moodCol = header.firstIndex(of: "心情"),
              let textCol = header.firstIndex(of: "日记") else { return 0 }
        var written = 0
        for row in rows.dropFirst() {
            guard let day = date(row.first ?? "") else { continue }
            let moodLabel = moodCol < row.count ? row[moodCol] : ""
            let text = textCol < row.count ? row[textCol] : ""
            let mood = Mood.allCases.first { $0.label == moodLabel }
            guard mood != nil || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let entry = DiaryStore.entry(on: day, context) ?? {
                let e = DiaryEntry(dayStart: day)
                context.insert(e)
                return e
            }()
            entry.moodRaw = mood?.rawValue ?? ""
            entry.text = text
            entry.updatedAt = Date()
            written += 1
        }
        return written
    }

    // MARK: helpers

    /// "2026-10-05" → start of that day in the app calendar.
    static func date(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let d = Cal.calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else {
            return nil
        }
        return Cal.dayStart(d)
    }

    /// "07:30" → 15, "24:00" → 48.
    static func slot(_ s: String) -> Int? {
        let p = s.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, (0...24).contains(p[0]), p[1] == 0 || p[1] == 30 else { return nil }
        let v = p[0] * 2 + p[1] / 30
        return v <= Cal.slotsPerDay ? v : nil
    }

    /// Finds categories by name, creating missing ones at the end of the list.
    private struct Categories {
        let context: ModelContext
        var byName: [String: UUID] = [:]
        var nextOrder = 0
        var created: [String] = []

        init(context: ModelContext) {
            self.context = context
            let all = (try? context.fetch(FetchDescriptor<PlanCategory>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
            for c in all where byName[c.name] == nil { byName[c.name] = c.uid }
            nextOrder = (all.map(\.sortOrder).max() ?? -1) + 1
        }

        mutating func uid(for name: String) -> UUID {
            if let u = byName[name] { return u }
            let look = Palette.defaultCategories.first { $0.name == name }.map { Swatch(fill: $0.fill, text: $0.text) }
                ?? Palette.swatches[(nextOrder + 5) % Palette.swatches.count]
            let c = PlanCategory(name: name, colorHex: look.fill, textHex: look.text, sortOrder: nextOrder)
            context.insert(c)
            nextOrder += 1
            byName[name] = c.uid
            created.append(name)
            return c.uid
        }
    }
}
