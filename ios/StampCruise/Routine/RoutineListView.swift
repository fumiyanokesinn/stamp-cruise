import StampCore
import SwiftUI

/// 「やること管理」の一覧（D-127・D-312）。編集の画面は editor で受け取る。
struct RoutineListView<Editor: View>: View {
    typealias EditorBuilder = (RoutineEditorStore, @escaping (Bool) -> Void, @escaping () -> Void) -> Editor

    let gateway: any RoutineGateway
    let onClose: () -> Void
    let editor: EditorBuilder

    @State private var store: RoutineListStore
    @State private var editing: EditingSession?
    /// 下へ払って閉じたときに読み直すか決めるため、開いている編集の store を覚える
    @State private var openedEditor: RoutineEditorStore?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(gateway: any RoutineGateway, onClose: @escaping () -> Void, @ViewBuilder editor: @escaping EditorBuilder) {
        self.gateway = gateway
        self.onClose = onClose
        self.editor = editor
        _store = State(initialValue: RoutineListStore(gateway: gateway))
    }

    /// 開いている編集の画面。複製で作り直すたびに id が変わり、開き直される
    private struct EditingSession: Identifiable {
        let id = UUID()
        let store: RoutineEditorStore
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            content
        }
        .task { await store.load() }
        .sheet(item: $editing, onDismiss: {
            // 保存・閉じるボタンは下で読み直し済み。下へ払った場合だけここで読み直す
            if let opened = openedEditor, opened.shouldReloadList { Task { await store.reload() } }
            openedEditor = nil
        }) { session in
            editor(session.store, { reload in
                openedEditor = nil
                editing = nil
                if reload { Task { await store.reload() } }
            }, {
                duplicate(session.store)
            })
        }
    }

    // MARK: - 見出しと閉じるボタン

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(RoutineText.listTitle)
                .font(Theme.font(.title2))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("routine.listTitle")

            Button(action: onClose) {
                Image(systemName: "chevron.down")
                    .font(Theme.iconFont(.title3, weight: .bold))
                    .foregroundStyle(Theme.cyan)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("閉じる")
            .accessibilityIdentifier("routine.closeButton")
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 8)
    }

    // MARK: - 本体

    @ViewBuilder private var content: some View {
        switch store.phase {
        case .loading:
            ProgressView()
                .controlSize(.large)
                .tint(Theme.cyan)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .offline:
            offline
        case .loaded:
            if store.sections.isEmpty {
                empty
            } else {
                list
            }
        }
    }

    private var offline: some View {
        ScrollView {
            VStack(spacing: 20) {
                SentenceText(HomeText.offline)
                    .font(Theme.font(.body))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("routine.offlineMessage")

                Button {
                    Task { await store.reload() }
                } label: {
                    Text(HomeText.retry)
                        .font(Theme.font(.body))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .frame(minWidth: 180, minHeight: 48)
                        .background(Theme.buttonFill, in: .capsule)
                        .overlay { Capsule().strokeBorder(Theme.cyan, lineWidth: 1.5) }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("routine.retryButton")
            }
            .padding(28)
            .frame(maxWidth: .infinity)
            .glassPanel()
            .padding(24)
        }
    }

    private var empty: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text(RoutineText.empty)
                    .font(Theme.font(.body))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("routine.emptyMessage")
                addButton
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .glassPanel()
            .padding(16)
        }
        .safeAreaInset(edge: .bottom) { noticeView }
    }

    private var list: some View {
        List {
            ForEach(store.sections) { section in
                Section {
                    ForEach(section.items) { row in
                        rowButton(row)
                            .listRowBackground(rowBackground)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    }
                    .onMove { offsets, destination in
                        Task { await store.move(freq: section.freq, from: offsets, to: destination) }
                    }
                } header: {
                    Text(section.title)
                        .font(Theme.font(.headline))
                        .foregroundStyle(.white)
                        .textCase(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("routine.section")
                }
            }

            Section {
                addButton
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        // 並び替えのつまみを常に出す
        .environment(\.editMode, .constant(.active))
        .safeAreaInset(edge: .bottom) { noticeView }
    }

    private var rowBackground: some View {
        ZStack {
            Theme.panelTint
            Theme.rowFill
        }
    }

    // MARK: - 行

    private func rowButton(_ row: RoutineRow) -> some View {
        Button {
            open(.edit(row.item.id), source: row.item)
        } label: {
            RoutineListRowView(row: row, isCompactLayout: dynamicTypeSize.isAccessibilitySize)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("routine.row")
    }

    // MARK: - 追加ボタンと案内

    private var addButton: some View {
        Button {
            open(.create, source: nil)
        } label: {
            Text(RoutineText.add)
                .font(Theme.font(.body))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(minWidth: 180, minHeight: 48)
                .background(Theme.buttonFill, in: .capsule)
                .overlay { Capsule().strokeBorder(Theme.cyan, lineWidth: 1.5) }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("routine.addButton")
    }

    @ViewBuilder private var noticeView: some View {
        if let notice = store.notice {
            SentenceText(notice)
                .font(Theme.font(.subheadline))
                .foregroundStyle(.white)
                .accessibilityIdentifier("routine.notice")
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(Theme.noticeFill, in: .rect(cornerRadius: 20))
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .strokeBorder(Theme.panelEdge, lineWidth: 1)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    // MARK: - 編集の画面を開く

    private func open(_ mode: RoutineEditorMode, source: RoutineItem?) {
        guard let data = store.data else { return }
        let opened = RoutineEditorStore(gateway: gateway, data: data, mode: mode, source: source)
        openedEditor = opened
        editing = EditingSession(store: opened)
    }

    /// 今の編集の値を元に、新規作成の編集の画面を開き直す
    private func duplicate(_ current: RoutineEditorStore) {
        guard let data = store.data else { return }
        guard case .edit(let id) = current.mode,
              let source = data.routines.first(where: { $0.id == id }) else { return }
        let opened = RoutineEditorStore(gateway: gateway, data: data, mode: .duplicate, source: source)
        openedEditor = opened
        editing = EditingSession(store: opened)
    }
}

/// 一覧の 1 行: アイコン・名前・時間帯・「おわり」・担当者のチップ。つまみは List が右端に出す。
private struct RoutineListRowView: View {
    let row: RoutineRow
    let isCompactLayout: Bool

    @ScaledMetric(relativeTo: .title3) private var iconWidth: CGFloat = 32

    var body: some View {
        // 大きい文字ではアイコンを名前の上に置き、名前に行の幅を全部使う
        let layout = isCompactLayout
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))

        layout {
            Image(systemName: RoutineIconCatalog.icon(named: row.item.icon).name)
                .font(Theme.iconFont(.title3))
                .foregroundStyle(Theme.cyan)
                .frame(width: iconWidth)
                .accessibilityLabel(RoutineIconCatalog.icon(named: row.item.icon).accessibilityLabel)

            VStack(alignment: .leading, spacing: 6) {
                Text(row.item.title)
                    .font(Theme.font(.body))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("routine.rowTitle")

                if let timeLabel = row.timeLabel {
                    Text(timeLabel)
                        .font(Theme.font(.subheadline))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("routine.rowTime")
                }

                if row.isFinished {
                    Text(RoutineText.finished)
                        .font(Theme.font(.footnote))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Theme.chipFill, in: .capsule)
                        .accessibilityIdentifier("routine.rowFinished")
                }

                HStack(spacing: 4) {
                    Image(systemName: "person")
                        .font(Theme.iconFont(.footnote, weight: .medium))
                        .accessibilityHidden(true)
                    Text(row.assigneeLabel)
                        .font(Theme.font(.footnote))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("routine.rowAssignee")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Theme.chipFill, in: .rect(cornerRadius: 14))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .contentShape(.rect)
    }
}
