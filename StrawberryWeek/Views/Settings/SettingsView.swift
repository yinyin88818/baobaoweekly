import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(FoldedHours.storageKey) private var foldedHours = FoldedHours.defaultValue
    @State private var showImporter = false
    @State private var importMessage: String?

    private static let presets: [(start: Int, end: Int)] = [(0, 24), (7, 24), (6, 23), (9, 17)]

    private var bounds: (start: Int, end: Int) { FoldedHours.visibleBounds(FoldedHours.decode(foldedHours)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("周计划显示的时段")
                        .font(Theme.rounded(13, .bold)).foregroundStyle(Theme.secondary)
                        .padding(.leading, 6)
                    Card { rangeCard }
                    Text("时段以外的时间在周计划里收成一条细栏，里面的计划不会删除。")
                        .font(Theme.rounded(12)).foregroundStyle(Theme.secondary)
                        .padding(.horizontal, 6)

                    Text("导入数据")
                        .font(Theme.rounded(13, .bold)).foregroundStyle(Theme.secondary)
                        .padding(.leading, 6).padding(.top, 14)
                    Card { importCard }
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("设置")
            .sheet(isPresented: $showImporter) {
                DocumentPicker(types: [.commaSeparatedText, .plainText]) { urls in
                    showImporter = false
                    runImport(urls)
                }
                .ignoresSafeArea()
            }
            .alert("导入结果", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
                Button("好") { importMessage = nil }
            } message: {
                Text(importMessage ?? "")
            }
        }
    }

    private var importCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("把另一台手机或旧版 App 导出的 CSV 搬进来")
                .font(Theme.rounded(14, .semibold)).foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 4) {
                step(1, "在旧 App 打开「报告」→「年度」")
                step(2, "点右上角导出 →「全部导出」，存到「文件」")
                step(3, "回到这里点下面的按钮，把 3 个文件一起选上")
            }
            Text("同一时间已有的计划、同一天已有的日记会被导入的内容替换；重复导入不会多出重复数据。")
                .font(Theme.rounded(11.5)).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button { showImporter = true } label: {
                Label("选择 CSV 文件导入", systemImage: "square.and.arrow.down")
                    .font(Theme.rounded(14, .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Theme.accent))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(n)").font(Theme.rounded(11, .bold)).foregroundStyle(.white)
                .frame(width: 17, height: 17).background(Circle().fill(Theme.accent.opacity(0.8)))
            Text(text).font(Theme.rounded(12.5)).foregroundStyle(Theme.ink)
        }
    }

    private func runImport(_ urls: [URL]) {
        let texts = urls.compactMap { (try? Data(contentsOf: $0)).flatMap(ReportImporter.decode) }
        let r = ReportImporter.importFiles(texts, into: context)
        var lines: [String] = []
        if r.blockSlots > 0 { lines.append("计划 \(Cal.hoursText(slots: r.blockSlots)) 小时") }
        if r.diaries > 0 { lines.append("日记 \(r.diaries) 篇") }
        if !r.newCategories.isEmpty { lines.append("新建类别：\(r.newCategories.joined(separator: "、"))（颜色可以在「管理类别」里改）") }
        let unread = r.unreadableFiles + (urls.count - texts.count)
        if unread > 0 { lines.append("\(unread) 个文件不是本 App 导出的表格，已跳过") }
        showResult(r.isEmpty && unread == 0 ? "这些文件里没有可以导入的内容。"
            : (r.isEmpty ? "" : "已导入：\n") + lines.joined(separator: "\n"))
    }

    /// The picker is still animating away when it reports back; an alert raised now gets dropped.
    private func showResult(_ message: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { importMessage = message }
    }

    private var rangeCard: some View {
        let b = bounds
        return VStack(spacing: 4) {
            Text(String(format: "%02d:00 — %02d:00", b.start, b.end))
                .font(Theme.rounded(28, .heavy)).monospacedDigit()
                .foregroundStyle(HourRangeSlider.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
                .contentTransition(.numericText())
            Text("\(b.end - b.start) HOURS · \(b.end - b.start) 小时")
                .font(Theme.rounded(11, .bold)).tracking(1)
                .foregroundStyle(HourRangeSlider.ink.opacity(0.6))
            HourRangeSlider(start: b.start, end: b.end) { s, e in
                withAnimation(.snappy(duration: 0.2)) {
                    foldedHours = FoldedHours.encode(FoldedHours.folded(showing: s, e))
                }
            }
            .padding(.top, 8)
            HStack(spacing: 6) {
                ForEach(Self.presets, id: \.start) { p in presetButton(p.start, p.end, selected: b == p) }
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)
    }

    private func presetButton(_ start: Int, _ end: Int, selected: Bool) -> some View {
        Button {
            withAnimation(.snappy) { foldedHours = FoldedHours.encode(FoldedHours.folded(showing: start, end)) }
        } label: {
            Text(String(format: "%02d – %02d", start, end))
                .font(Theme.rounded(12, .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .foregroundStyle(HourRangeSlider.ink.opacity(selected ? 1 : 0.75))
                .background(Capsule().fill(selected ? HourRangeSlider.startColor.opacity(0.35) : .white))
                .overlay(Capsule().strokeBorder(selected ? HourRangeSlider.startColor : Theme.line, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}

/// Two-thumb slider over whole hours 0…24. The range always covers at least one hour.
struct HourRangeSlider: View {
    static let ink = Color(hex: "8A789A")
    static let startColor = Color(hex: "E8B4C8")
    static let endColor = Color(hex: "B8DDD4")
    private static let middleColor = Color(hex: "D4C2EA")

    let start: Int
    let end: Int
    var onChange: (_ start: Int, _ end: Int) -> Void

    private let thumb: CGFloat = 24
    private let track: CGFloat = 10
    /// Center line of the track; the value bubbles sit above it.
    private let trackY: CGFloat = 36
    private let haptic = UISelectionFeedbackGenerator()

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width - thumb
                let x = { (h: Int) in thumb / 2 + w * CGFloat(h) / 24 }
                ZStack(alignment: .topLeading) {
                    Capsule().fill(Color(hex: "ECE6EB"))
                        .frame(width: geo.size.width, height: track)
                        .offset(y: trackY - track / 2)
                    Capsule()
                        .fill(LinearGradient(colors: [Self.startColor, Self.middleColor, Self.endColor],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(0, x(end) - x(start)), height: track)
                        .offset(x: x(start), y: trackY - track / 2)
                    knob(hour: start, color: Self.startColor, label: "开始", x: x(start)) { h in
                        onChange(min(h, end - 1), end)
                    } toHour: { hour(at: $0, width: w) }
                    knob(hour: end, color: Self.endColor, label: "结束", x: x(end)) { h in
                        onChange(start, max(h, start + 1))
                    } toHour: { hour(at: $0, width: w) }
                }
                .coordinateSpace(name: "track")
            }
            .frame(height: 56)
            scale
        }
    }

    private func hour(at x: CGFloat, width w: CGFloat) -> Int {
        min(24, max(0, Int(((x - thumb / 2) / w * 24).rounded())))
    }

    /// The value bubble above a thumb plus the thumb itself (centered on the track); drag to pick an hour.
    private func knob(hour h: Int, color: Color, label: String, x: CGFloat,
                      set: @escaping (Int) -> Void, toHour: @escaping (CGFloat) -> Int) -> some View {
        let drag = DragGesture(minimumDistance: 0, coordinateSpace: .named("track"))
            .onChanged { v in
                let new = toHour(v.location.x)
                if new != h { haptic.selectionChanged(); set(new) }
            }
        return ZStack {
            Text("\(h)")
                .font(Theme.rounded(12, .bold)).monospacedDigit()
                .foregroundStyle(Self.ink)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color.opacity(0.45)))
                .position(x: x, y: 10)
                .gesture(drag)
            Circle().fill(color)
                .frame(width: thumb - 6, height: thumb - 6)
                .padding(3)
                .background(Circle().fill(.white))
                .shadow(color: Self.ink.opacity(0.25), radius: 4, y: 2)
                .frame(width: 40, height: 40)      // bigger touch target than the thumb
                .contentShape(Circle())
                .position(x: x, y: trackY)
                .gesture(drag)
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(h) 点")
        .accessibilityAdjustableAction { dir in
            set(dir == .increment ? min(24, h + 1) : max(0, h - 1))
        }
    }

    private var scale: some View {
        GeometryReader { geo in
            let w = geo.size.width - thumb
            ForEach(Array(stride(from: 0, through: 24, by: 3)), id: \.self) { h in
                VStack(spacing: 4) {
                    Rectangle().fill(Self.ink.opacity(0.35)).frame(width: 1.5, height: 5)
                    Text("\(h)").font(Theme.rounded(10.5, .semibold)).monospacedDigit()
                        .foregroundStyle(Self.ink.opacity(0.75))
                }
                .fixedSize()
                .position(x: thumb / 2 + w * CGFloat(h) / 24, y: 11)
            }
        }
        .frame(height: 24)
    }
}
