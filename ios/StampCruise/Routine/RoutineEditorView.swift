import StampCore
import SwiftUI

/// 編集の 3 画面で使う部品と、画面にしか出ない短い文言（RoutineText に無いもの）。
enum RoutineEditorKit {
    enum Label {
        static let editTitle = "やることを編集"
        static let createTitle = "やることを登録"
        static let save = "保存"
        static let cancel = "キャンセル"
        static let nameField = "名前"
        static let startDate = "開始日"
        static let timeOfDay = "時間帯（任意）"
        static let timeSet = "時間帯を決める"
        static let timeClear = "なし"
        static let timeSuffix = "ごろ"
        static let repeatTitle = "繰り返し"
        static let assignees = "だれがやる？（複数えらべる）"
        static let assigneeNote = "担当者ごとにスタンプを押します"
        static let nextDays = "次の予定"
        static let icon = "アイコン"
        static let customTitle = "カスタムの繰り返し"
        static let done = "完了"
        static let back = "もどる"
        static let iconTitle = "アイコンをえらぶ"
        static let all = "すべて"
    }

    /// 上の帯。幅が足りない大きい文字では、題を上に置いてボタンを下に並べる。
    struct TopBar<Leading: View, Trailing: View>: View {
        let title: String
        let titleIdentifier: String
        @ViewBuilder let leading: Leading
        @ViewBuilder let trailing: Trailing

        @Environment(\.dynamicTypeSize) private var dynamicTypeSize

        var body: some View {
            let heading = Text(title)
                .font(Theme.font(.headline))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(titleIdentifier)

            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    heading
                    HStack(spacing: 12) {
                        leading
                        Spacer(minLength: 0)
                        trailing
                    }
                }
            } else {
                HStack(spacing: 8) {
                    leading
                    Spacer(minLength: 4)
                    heading
                    Spacer(minLength: 4)
                    trailing
                }
            }
        }
    }

    /// 帯の左右のボタン。主ボタンはゴールド。
    struct BarButton: View {
        let title: String
        let identifier: String
        var isPrimary = false
        var isEnabled = true
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Text(title)
                    .font(Theme.font(.body))
                    .foregroundStyle(isPrimary ? Theme.choiceFill : .white)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background {
                        if isPrimary { Capsule().fill(Theme.gold) }
                    }
                    .opacity(isEnabled ? 1 : 0.4)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .accessibilityIdentifier(identifier)
        }
    }

    /// 選んだものはシアンの塗りに濃い文字、選んでいないものはシアンの縁だけ。
    struct ChoiceChip: View {
        let title: String
        let isSelected: Bool
        let identifier: String
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Text(title)
                    .font(Theme.font(.body))
                    .foregroundStyle(isSelected ? Theme.choiceFill : .white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected { Capsule().fill(Theme.cyan) }
                    }
                    .overlay { Capsule().strokeBorder(Theme.cyan, lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier(identifier)
        }
    }

    /// 1 枚のガラスのパネルに行を並べる。
    struct Panel<Content: View>: View {
        @ViewBuilder let content: Content

        var body: some View {
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel(cornerRadius: 24)
        }
    }

    struct Row<Content: View>: View {
        var showsDivider = true
        @ViewBuilder let content: Content

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                content
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if showsDivider { Divider().overlay(Theme.panelEdge.opacity(0.5)) }
            }
        }
    }

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    /// 家族の日付 ↔ 日付ピッカーの Date。端末の時刻帯を使わず UTC の暦で往復する。
    static func date(_ day: FamilyDay) -> Date {
        utc.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? Date()
    }

    static func day(_ date: Date) -> FamilyDay? {
        let parts = utc.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return FamilyDay(isoDate: String(format: "%04d-%02d-%02d", year, month, day))
    }

    /// 開始日・終了日の範囲（2000-01-01〜2099-12-31）。
    static let dayRange: ClosedRange<Date> = {
        let first = utc.date(from: DateComponents(year: 2000, month: 1, day: 1, hour: 12))!
        let last = utc.date(from: DateComponents(year: 2099, month: 12, day: 31, hour: 12))!
        return first...last
    }()
}

extension View {
    /// 日付ピッカーを家族の日付（UTC の暦）で動かし、暗い背景で読める見た目にする。
    func routineEditorEnvironment() -> some View {
        environment(\.calendar, RoutineEditorKit.utc)
            .environment(\.timeZone, .gmt)
            .environment(\.locale, Locale(identifier: "ja_JP"))
            .environment(\.colorScheme, .dark)
            .tint(Theme.cyan)
    }
}

/// やることの編集・新規登録・複製の画面（D-312）。状態は RoutineEditorStore だけ。
struct RoutineEditorView: View {
    let store: RoutineEditorStore
    let onClose: (Bool) -> Void
    let onDuplicate: () -> Void

    private enum Page { case editor, custom, icon }

    @State private var page = Page.editor
    @State private var isConfirmingDelete = false
    @State private var isRepeatExpanded = false

    var body: some View {
        ZStack {
            SpaceBackground()
            switch page {
            case .editor: editor
            case .custom: RoutineCustomRepeatView(store: store) { page = .editor }
            case .icon: RoutineIconPickerView(store: store) { page = .editor }
            }
        }
        .routineEditorEnvironment()
    }

    private var isEdit: Bool {
        if case .edit = store.mode { return true }
        return false
    }

    private var editor: some View {
        VStack(spacing: 0) {
            RoutineEditorKit.TopBar(
                title: isEdit ? RoutineEditorKit.Label.editTitle : RoutineEditorKit.Label.createTitle,
                titleIdentifier: "routine.editTitle"
            ) {
                RoutineEditorKit.BarButton(
                    title: RoutineEditorKit.Label.cancel, identifier: "routine.cancelButton"
                ) { onClose(store.shouldReloadList) }
            } trailing: {
                RoutineEditorKit.BarButton(
                    title: RoutineEditorKit.Label.save, identifier: "routine.saveButton",
                    isPrimary: true, isEnabled: store.canSave
                ) {
                    Task { if await store.save() != nil { onClose(true) } }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollView {
                VStack(spacing: 16) {
                    basics
                    repeatPanel
                    assigneePanel
                    nextDaysPanel
                    messages
                    if isEdit { actions }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .disabled(store.isSending)
        }
        .overlay { if isConfirmingDelete { deleteConfirmation } }
    }

    // MARK: アイコン・名前・開始日・時間帯

    private var basics: some View {
        RoutineEditorKit.Panel {
            RoutineEditorKit.Row {
                HStack(spacing: 12) {
                    Button { page = .icon } label: {
                        Image(systemName: RoutineIconCatalog.icon(named: store.icon).name)
                            .font(Theme.iconFont(.title2))
                            .foregroundStyle(Theme.cyan)
                            .frame(width: 52, height: 52)
                            .background(Theme.chipFill, in: .circle)
                            .overlay { Circle().strokeBorder(Theme.cyan, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(RoutineEditorKit.Label.icon)
                    .accessibilityValue(RoutineIconCatalog.icon(named: store.icon).accessibilityLabel)
                    .accessibilityIdentifier("routine.iconButton")

                    TextField(
                        "",
                        text: Binding(get: { store.name }, set: { store.setName($0) }),
                        prompt: Text(RoutineEditorKit.Label.nameField).foregroundStyle(.white.opacity(0.6)),
                        axis: .vertical
                    )
                    .font(Theme.font(.body))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("routine.nameField")
                }
            }

            RoutineEditorKit.Row {
                labeled(RoutineEditorKit.Label.startDate) {
                    DatePicker(
                        RoutineEditorKit.Label.startDate,
                        selection: Binding(
                            get: { RoutineEditorKit.date(store.startDate) },
                            set: { if let day = RoutineEditorKit.day($0) { store.setStartDate(day) } }
                        ),
                        in: RoutineEditorKit.dayRange,
                        displayedComponents: .date
                    )
                    .labelsHidden()
                    .accessibilityIdentifier("routine.startDate")
                }
            }

            RoutineEditorKit.Row(showsDivider: false) { timeRow }
        }
    }

    @ViewBuilder
    private var timeRow: some View {
        if let time = store.timeOfDay {
            labeled(RoutineEditorKit.Label.timeOfDay, titleOnOneLine: true) {
                HStack(spacing: 8) {
                    DatePicker(
                        RoutineEditorKit.Label.timeOfDay,
                        selection: Binding(get: { Self.date(time) }, set: { store.setTimeOfDay(Self.time($0)) }),
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .accessibilityIdentifier("routine.timePicker")
                    Text(RoutineEditorKit.Label.timeSuffix)
                        .font(Theme.font(.body))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                    Button { store.setTimeOfDay(nil) } label: {
                        Text(RoutineEditorKit.Label.timeClear)
                            .font(Theme.font(.body))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .overlay { Capsule().strokeBorder(Theme.cyan, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("routine.timeClear")
                }
            }
        } else {
            Button { store.setTimeOfDay("08:00") } label: {
                HStack {
                    Text(RoutineEditorKit.Label.timeOfDay)
                        .font(Theme.font(.body))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "plus")
                        .font(Theme.iconFont(.body))
                        .foregroundStyle(Theme.cyan)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(RoutineEditorKit.Label.timeOfDay)
            .accessibilityHint(RoutineEditorKit.Label.timeSet)
            .accessibilityIdentifier("routine.timeToggle")
        }
    }

    /// 時間帯は 5 分刻み。ピッカーの Date は UTC の暦で往復する。
    private static func date(_ time: String) -> Date {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        return RoutineEditorKit.utc.date(
            from: DateComponents(year: 2000, month: 1, day: 1, hour: parts.first ?? 8, minute: parts.last ?? 0)
        ) ?? Date()
    }

    private static func time(_ date: Date) -> String {
        let parts = RoutineEditorKit.utc.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// 項目名と値を横に並べる。幅が足りなければ縦に積む。
    /// titleOnOneLine: 横並びのときは項目名を 1 行で出す。入りきらなければ項目名の下の行に値を置く
    private func labeled<Value: View>(
        _ title: String, titleOnOneLine: Bool = false, @ViewBuilder value: () -> Value
    ) -> some View {
        let value = value()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                if titleOnOneLine {
                    labelText(title).lineLimit(1).fixedSize()
                } else {
                    labelText(title)
                }
                Spacer(minLength: 8)
                value
            }
            VStack(alignment: .leading, spacing: 8) {
                labelText(title)
                value
            }
        }
    }

    private func labelText(_ title: String) -> some View {
        Text(title)
            .font(Theme.font(.body))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: 繰り返し

    private var repeatPanel: some View {
        RoutineEditorKit.Panel {
            RoutineEditorKit.Row(showsDivider: isRepeatExpanded) {
                Button { isRepeatExpanded.toggle() } label: {
                    labeled(RoutineEditorKit.Label.repeatTitle) {
                        HStack(spacing: 8) {
                            Text(store.summary)
                                .font(Theme.font(.subheadline))
                                .foregroundStyle(Theme.cyan)
                                .multilineTextAlignment(.trailing)
                                .fixedSize(horizontal: false, vertical: true)
                            Image(systemName: isRepeatExpanded ? "chevron.up" : "chevron.down")
                                .font(Theme.iconFont(.subheadline))
                                .foregroundStyle(Theme.cyan)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(RoutineEditorKit.Label.repeatTitle)
                .accessibilityValue(store.summary)
                .accessibilityIdentifier("routine.repeatButton")
            }

            if isRepeatExpanded { repeatChoices }
        }
    }

    @ViewBuilder
    private var repeatChoices: some View {
        Group {
            ForEach(Array(store.presets.enumerated()), id: \.offset) { _, preset in
                let isSelected = store.selectedPreset == preset
                RoutineEditorKit.Row {
                    Button {
                        store.selectPreset(preset)
                        isRepeatExpanded = false
                    } label: {
                        choiceLabel(preset.title, isSelected: isSelected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("routine.repeatPreset")
                }
            }

            RoutineEditorKit.Row(showsDivider: false) {
                Button {
                    isRepeatExpanded = false
                    page = .custom
                } label: {
                    choiceLabel(RoutineText.custom, isSelected: store.selectedPreset == nil, showsChevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("routine.repeatCustom")
            }
        }
    }

    private func choiceLabel(_ title: String, isSelected: Bool, showsChevron: Bool = false) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(Theme.font(.body))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(Theme.iconFont(.subheadline))
                    .foregroundStyle(Theme.cyan)
            }
            if isSelected {
                Image(systemName: "checkmark")
                    .font(Theme.iconFont(.body, weight: .bold))
                    .foregroundStyle(Theme.cyan)
            }
        }
        .contentShape(.rect)
    }

    // MARK: 担当者・次の予定・案内

    private var assigneePanel: some View {
        RoutineEditorKit.Panel {
            RoutineEditorKit.Row(showsDivider: false) {
                VStack(alignment: .leading, spacing: 12) {
                    labelText(RoutineEditorKit.Label.assignees)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                        ForEach(store.members, id: \.id) { member in
                            RoutineEditorKit.ChoiceChip(
                                title: member.displayName,
                                isSelected: store.assigneeIds.contains(member.id),
                                identifier: "routine.assignee"
                            ) { store.toggleAssignee(member.id) }
                        }
                    }
                    Text(RoutineEditorKit.Label.assigneeNote)
                        .font(Theme.font(.footnote))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var nextDaysPanel: some View {
        RoutineEditorKit.Panel {
            RoutineEditorKit.Row(showsDivider: false) {
                VStack(alignment: .leading, spacing: 6) {
                    labelText(RoutineEditorKit.Label.nextDays)
                    Text(store.nextDaysText)
                        .font(Theme.font(.body))
                        .foregroundStyle(Theme.cyan)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("routine.nextDays")
                }
            }
        }
    }

    @ViewBuilder
    private var messages: some View {
        if let guidance = store.guidance {
            message(guidance, identifier: "routine.guidance")
        }
        if let notice = store.notice {
            message(notice, identifier: "routine.notice")
        }
    }

    private func message(_ text: String, identifier: String) -> some View {
        Text(text)
            .font(Theme.font(.subheadline))
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.noticeFill, in: .rect(cornerRadius: 18))
            .accessibilityIdentifier(identifier)
    }

    // MARK: 複製・削除

    private var actions: some View {
        VStack(spacing: 12) {
            actionButton(RoutineText.duplicate, identifier: "routine.duplicateButton") { onDuplicate() }
            actionButton(RoutineText.delete, identifier: "routine.deleteButton") { isConfirmingDelete = true }
        }
    }

    private func actionButton(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(.body))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .glassPanel(cornerRadius: 20)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    /// 標準の destructive を使わない自前の確認。赤い見た目にしない。
    private var deleteConfirmation: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { isConfirmingDelete = false }
            ScrollView {
                VStack(spacing: 16) {
                    Text(RoutineText.deleteConfirmation)
                        .font(Theme.font(.body))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    RoutineEditorKit.ChoiceChip(
                        title: RoutineText.deleteConfirm, isSelected: true, identifier: "routine.deleteConfirm"
                    ) {
                        isConfirmingDelete = false
                        Task { if await store.archive() { onClose(true) } }
                    }
                    RoutineEditorKit.ChoiceChip(
                        title: RoutineText.deleteCancel, isSelected: false, identifier: "routine.deleteCancel"
                    ) { isConfirmingDelete = false }
                }
                .padding(20)
                .background(Theme.choiceFill, in: .rect(cornerRadius: 24))
                .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.panelEdge, lineWidth: 1) }
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .accessibilityAddTraits(.isModal)
    }
}
