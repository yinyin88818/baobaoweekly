import SwiftUI
import UIKit

/// The diary date picker: a system calendar with a small heart under every day that has a diary.
/// (SwiftUI's graphical DatePicker can't decorate individual days.)
struct DiaryCalendarView: UIViewRepresentable {
    @Binding var selection: Date
    /// Day starts (Cal.dayStart) of days with a non-empty diary.
    let diaryDays: Set<Date>

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICalendarView {
        let v = UICalendarView()
        v.calendar = Cal.calendar
        v.locale = Locale(identifier: "zh_CN")
        v.tintColor = UIColor(Theme.accent)
        v.delegate = context.coordinator
        let comps = Cal.calendar.dateComponents([.year, .month, .day], from: selection)
        let single = UICalendarSelectionSingleDate(delegate: context.coordinator)
        single.selectedDate = comps
        v.selectionBehavior = single
        v.visibleDateComponents = comps
        return v
    }

    func updateUIView(_ v: UICalendarView, context: Context) {
        context.coordinator.parent = self
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        let w = proposal.width ?? 360
        let h = uiView.systemLayoutSizeFitting(CGSize(width: w, height: UIView.layoutFittingCompressedSize.height),
                                               withHorizontalFittingPriority: .required,
                                               verticalFittingPriority: .fittingSizeLevel).height
        return CGSize(width: w, height: h)
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        var parent: DiaryCalendarView
        init(_ parent: DiaryCalendarView) { self.parent = parent }

        func calendarView(_ calendarView: UICalendarView,
                          decorationFor dateComponents: DateComponents) -> UICalendarView.Decoration? {
            guard let d = Cal.calendar.date(from: dateComponents),
                  parent.diaryDays.contains(Cal.dayStart(d)) else { return nil }
            return .image(UIImage(systemName: "heart.fill"), color: UIColor(Theme.title), size: .small)
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate dateComponents: DateComponents?) {
            guard let dateComponents, let d = Cal.calendar.date(from: dateComponents) else { return }
            parent.selection = d
        }
    }
}
