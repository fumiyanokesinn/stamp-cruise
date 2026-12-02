import StampCore
import SwiftUI

/// カスタムの繰り返し。draft は画面の中だけで持ち、完了で store.applyCustom する。
struct RoutineCustomRepeatView: View {
    let store: RoutineEditorStore
    let onClose: () -> Void

    @State private var draft: RoutineCustomDraft
    @ScaledMetric(relativeTo: .body) private var circleSize: CGFloat = 46
    /// 曜日の丸。7 個を幅 320pt に 1 行で並べるため 40pt（7×40=280）。押せる高さは 44pt 以上
    @ScaledMetric(relativeTo: .body) private var weekdaySize: CGFloat = 40
    @ScaledMetric(relativeTo: .body) private var weekdayTapHeight: CGFloat = 44

    init(store: RoutineEditorStore, onClose: @escaping () -> Void) {
        self.store = store
        self.onClose = onClose
        _draft = State(initialValue: store.customDraft)
    }

    private var start: FamilyDay { store.startDate }
    private var rule: RoutineRule { draft.rule(start: start) }

    private var guidance: String? {
        switch rule.validate() {
        case nil: nil
        case .weekdays: RoutineText.weekdayRequired
        case .until: RoutineText.invalidUntil
        default: nil
        }
    }

    private var canFinish: Bool { rule.validate() == nil }

    var body: some View {
        VStack(spacing: 0) {
            RoutineEditorKit.TopBar(
                title: RoutineEditorKit.Label.customTitle, titleIdentifier: "routine.customTitle"
            ) {
                RoutineEditorKit.BarButton(
                    title: RoutineEditorKit.Label.cancel, identifier: "routine.customCancel", action: onClose
                )
            } trailing: {
                RoutineEditorKit.BarButton(
                    title: RoutineEditorKit.Label.done, identifier: "routine.customDone",
                    isPrimary: true, isEnabled: canFinish
                ) {
                    store.applyCustom(draft)
                    onClose()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollView {
                VStack(spacing: 16) {
                    intervalPanel
                    detailPanel
                    endPanel
                    summaryPanel
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    // MARK: 間隔と単位

    private var intervalPanel: some View {
        RoutineEditorKit.Panel {
            RoutineEditorKit.Row {
                VStack(alignment: .leading, spacing: 12) {
                    heading("繰り返す間隔")
                    stepper(
                        value: draft.interval, range: 1...99, suffix: draft.unit.title,
                        identifier: "routine.customInterval"
                    ) { draft.interval = $0 }
                    Text(RoutineRepeat.intervalSentence(unit: draft.unit, interval: draft.interval))
                        .font(Theme.font(.body))
                        .foregroundStyle(Theme.cyan)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("routine.customIntervalSentence")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                        ForEach(RoutineCustomDraft.Unit.allCases, id: \.self) { unit in
                            RoutineEditorKit.ChoiceChip(
                                title: unit.title, isSelected: draft.unit == unit, identifier: "routine.customUnit"
                            ) { draft.selectUnit(unit, start: start) }
                        }
                    }
                }
            }
        }
    }

    /// − 値 ＋。値の後ろに単位などを付けられる。
    private func stepper(
        value: Int, range: ClosedRange<Int>, suffix: String, identifier: String,
        set: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 14) {
            stepButton("minus", label: "へらす", isEnabled: value > range.lowerBound) { set(value - 1) }
            Text("\(value) \(suffix)")
                .font(Theme.font(.title3))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 60)
                .accessibilityIdentifier(identifier)
            stepButton("plus", label: "ふやす", isEnabled: value < range.upperBound) { set(value + 1) }
        }
    }

    private func stepButton(_ symbol: String, label: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Theme.iconFont(.body, weight: .bold))
                .foregroundStyle(Theme.cyan)
                .frame(width: circleSize, height: circleSize)
                .overlay { Circle().strokeBorder(Theme.cyan, lineWidth: 1) }
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    // MARK: 曜日・月の日・年の月日

    @ViewBuilder
    private var detailPanel: some View {
        switch draft.unit {
        case .day:
            EmptyView()
        case .week:
            RoutineEditorKit.Panel {
                RoutineEditorKit.Row(showsDivider: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        heading("曜日（複数えらべる）")
                        // 7 個が入る幅なら 1 行。文字が大きく入らないときだけ折り返す
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 0) {
                                ForEach(RoutineWeekday.displayOrder, id: \.rawValue) { weekday in
                                    weekdayCircle(weekday)
                                }
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: weekdaySize), spacing: 0)], spacing: 0) {
                                ForEach(RoutineWeekday.displayOrder, id: \.rawValue) { weekday in
                                    weekdayCircle(weekday)
                                }
                            }
                        }
                        if let guidance, rule.validate() == .weekdays { note(guidance) }
                    }
                }
            }
        case .month:
            choicePanel(
                draft.monthChoices(start: start).map { choice in
                    (title: monthTitle(choice), isSelected: draft.monthChoice == choice,
                     pick: { draft.monthChoice = choice })
                }
            )
        case .year:
            choicePanel(
                draft.yearChoices(start: start).map { choice in
                    (title: "\(choice.month)月\(choice.day)日",
                     isSelected: draft.yearMonth == choice.month && draft.yearDay == choice.day,
                     pick: { draft.yearMonth = choice.month; draft.yearDay = choice.day })
                }
            )
        }
    }

    private func weekdayCircle(_ weekday: RoutineWeekday) -> some View {
        let isSelected = draft.weekdays.contains(weekday.rawValue)
        return Button {
            if isSelected {
                draft.weekdays.removeAll { $0 == weekday.rawValue }
            } else {
                draft.weekdays.append(weekday.rawValue)
            }
        } label: {
            Text(weekday.symbol)
                .font(Theme.font(.body))
                .foregroundStyle(isSelected ? Theme.choiceFill : .white)
                .frame(width: weekdaySize, height: weekdaySize)
                .background { if isSelected { Circle().fill(Theme.cyan) } }
                .overlay { Circle().strokeBorder(Theme.cyan, lineWidth: 1) }
                .frame(minWidth: weekdaySize, maxWidth: .infinity, minHeight: weekdayTapHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(weekday.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("routine.customWeekday")
    }

    /// 月の日の決め方の見出し。「毎月」の形に揃える。
    private func monthTitle(_ choice: RoutineCustomDraft.MonthChoice) -> String {
        var monthly = RoutineRule(freq: .monthly, startDate: start)
        switch choice {
        case .day(let day): monthly.monthDay = day
        case .nth(let week, let weekday): monthly.weekOfMonth = week; monthly.weekday = weekday
        case .last(let weekday): monthly.weekOfMonth = -1; monthly.weekday = weekday
        }
        return RoutineRepeat.summary(monthly)
    }

    private func choicePanel(_ choices: [(title: String, isSelected: Bool, pick: () -> Void)]) -> some View {
        RoutineEditorKit.Panel {
            RoutineEditorKit.Row { heading("日の決め方") }
            ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                RoutineEditorKit.Row(showsDivider: index < choices.count - 1) {
                    Button(action: choice.pick) {
                        HStack(spacing: 10) {
                            Text(choice.title)
                                .font(Theme.font(.body))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if choice.isSelected {
                                Image(systemName: "checkmark")
                                    .font(Theme.iconFont(.body, weight: .bold))
                                    .foregroundStyle(Theme.cyan)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(choice.isSelected ? .isSelected : [])
                    .accessibilityIdentifier("routine.customMonthChoice")
                }
            }
        }
    }

    // MARK: 終わり

    private var endPanel: some View {
        RoutineEditorKit.Panel {
            RoutineEditorKit.Row(showsDivider: false) {
                VStack(alignment: .leading, spacing: 12) {
                    heading("終わり")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                        endChip("なし", isSelected: draft.end == .none) { draft.end = .none }
                        endChip("終了日", isSelected: isUntil) { if !isUntil { draft.end = .until(start) } }
                        endChip("回数", isSelected: isCount) { if !isCount { draft.end = .count(10) } }
                    }
                    switch draft.end {
                    case .none:
                        EmptyView()
                    case .until(let day):
                        DatePicker(
                            "終了日",
                            selection: Binding(
                                get: { RoutineEditorKit.date(day) },
                                set: { if let next = RoutineEditorKit.day($0) { draft.end = .until(next) } }
                            ),
                            in: RoutineEditorKit.dayRange,
                            displayedComponents: .date
                        )
                        .labelsHidden()
                        .routineEditorEnvironment()
                        .accessibilityIdentifier("routine.customUntil")
                        if rule.validate() == .until, let guidance { note(guidance) }
                    case .count(let count):
                        stepper(
                            value: count, range: 1...999, suffix: "回", identifier: "routine.customCount"
                        ) { draft.end = .count($0) }
                    }
                }
            }
        }
    }

    private var isUntil: Bool { if case .until = draft.end { true } else { false } }
    private var isCount: Bool { if case .count = draft.end { true } else { false } }

    private func endChip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        RoutineEditorKit.ChoiceChip(title: title, isSelected: isSelected, identifier: "routine.customEnd", action: action)
    }

    // MARK: まとめ

    private var summaryPanel: some View {
        RoutineEditorKit.Panel {
            RoutineEditorKit.Row(showsDivider: false) {
                Text("まとめ: \(RoutineRepeat.summary(rule))")
                    .font(Theme.font(.body))
                    .foregroundStyle(Theme.cyan)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("routine.customSummary")
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(Theme.font(.subheadline))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Theme.font(.subheadline))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("routine.guidance")
    }
}
