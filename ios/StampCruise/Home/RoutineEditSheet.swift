import StampCore
import SwiftUI

/// やることを登録・直すシート
struct RoutineEditSheet: View {
    static let rowColor = Color(red: 0.07, green: 0.16, blue: 0.32)

    let store: CoreStore

    @Environment(\.dismiss) private var dismiss
    @State private var editor: RoutineEditor
    @State private var picker: CuePicker?

    init(store: CoreStore, routine: Routine?) {
        self.store = store
        _editor = State(initialValue: routine.map { RoutineEditor(store: store, editing: $0) }
            ?? RoutineEditor(store: store))
    }

    private var isEditing: Bool { editor.original != nil }

    var body: some View {
        NavigationStack {
            Form {
                cueSection
                titleSection
                if let sentence = editor.sentence {
                    Section {
                        Text(sentence)
                            .font(Theme.font(.title3))
                            .foregroundStyle(VoyageStyle.gold)
                            .listRowBackground(Color.clear)
                            .accessibilityIdentifier("edit.sentence")
                    }
                }
                if let message = editor.message {
                    Section {
                        Text(message)
                            .font(Theme.font(.body))
                            .listRowBackground(Color.clear)
                            .accessibilityIdentifier("edit.message")
                    }
                }
                if isEditing {
                    Section {
                        Button(CoreText.archiveRoutine, role: .destructive) {
                            run { await editor.archive() }
                        }
                        .font(Theme.font(.body))
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("edit.archive")
                    }
                    .listRowBackground(Self.rowColor)
                }
            }
            .disabled(editor.isSaving)
            .scrollContentBackground(.hidden)
            .background(VoyageStyle.navy)
            .navigationTitle(isEditing ? CoreText.editRoutine : CoreText.addRoutine)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .navigationDestination(isPresented: Binding(
                get: { picker != nil }, set: { if !$0 { picker = nil } }
            )) {
                if let picker {
                    CuePickerView(picker: picker) { editor.cueId = $0 }
                }
            }
        }
        .foregroundStyle(.white)
        .tint(VoyageStyle.sea)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(editor.isSaving)
        .onChange(of: editor.message) { _, message in
            if let message { VoiceOver.announce(message) }
        }
    }

    private var cueSection: some View {
        Section {
            Button {
                picker = CuePicker(store: store, selectedId: editor.cueId)
            } label: {
                HStack {
                    if let cue = editor.cue {
                        Label(cue.title, systemImage: cue.iconName)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.white.opacity(0.4))
                        .accessibilityHidden(true)
                }
                .font(Theme.font(.body))
                .foregroundStyle(.white)
                .contentShape(.rect)
            }
            .accessibilityIdentifier("edit.cue")
        } header: {
            heading(CoreText.cueHeading)
        }
        .listRowBackground(Self.rowColor)
    }

    private var titleSection: some View {
        Section {
            TextField(CoreText.routinePlaceholder, text: $editor.title)
                .font(Theme.font(.body))
                .accessibilityIdentifier("edit.title")
            if !editor.suggestions.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(editor.suggestions, id: \.self) { suggestion in
                            Button(suggestion) { editor.title = suggestion }
                                .font(Theme.font(.body))
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("edit.suggestion")
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        } header: {
            heading(CoreText.routineHeading)
        }
        .listRowBackground(Self.rowColor)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(Theme.font(.headline)).foregroundStyle(.white)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(CoreText.cancel, systemImage: "xmark") { dismiss() }
                .disabled(editor.isSaving)
                .accessibilityIdentifier("edit.cancel")
        }
        ToolbarItem(placement: .confirmationAction) {
            if editor.isSaving {
                ProgressView()
            } else {
                Button(CoreText.save, systemImage: "checkmark") {
                    SoundPlayer.shared.play(.tap)
                    run { await editor.save() }
                }
                .disabled(!editor.canSave)
                .accessibilityIdentifier("edit.save")
            }
        }
    }

    private func run(_ operation: @escaping @MainActor () async -> Bool) {
        Task {
            if await operation() { dismiss() }
        }
    }
}
