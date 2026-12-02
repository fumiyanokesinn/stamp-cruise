import StampCore
import SwiftUI

/// きっかけを選ぶ・並べる・作る
struct CuePickerView: View {
    let picker: CuePicker
    let onSelect: (UUID) -> Void

    @State private var isMaking = false
    @State private var newTitle = ""

    var body: some View {
        List {
            Section {
                ForEach(picker.cues) { row($0) }
                    .onMove { source, destination in
                        Task { await picker.move(from: source, to: destination) }
                    }
                    .moveDisabled(picker.isSending)
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(CoreText.cueOrderHint)
                    if let message = picker.message {
                        Text(message).accessibilityIdentifier("cue.message")
                    }
                }
                .font(Theme.font(.footnote))
                .foregroundStyle(.white)
            }
            .listRowBackground(RoutineEditSheet.rowColor)
            Section {
                Button {
                    isMaking = true
                } label: {
                    Label(CoreText.makeCue, systemImage: "plus").foregroundStyle(.white)
                }
                .disabled(picker.isSending)
                .accessibilityIdentifier("cue.make")
            }
            .listRowBackground(RoutineEditSheet.rowColor)
        }
        .font(Theme.font(.body))
        .scrollContentBackground(.hidden)
        .background(VoyageStyle.navy)
        .navigationTitle(CoreText.cueHeading)
        .navigationBarTitleDisplayMode(.inline)
        .alert(CoreText.makeCueTitle, isPresented: $isMaking) {
            TextField(CoreText.makeCuePlaceholder, text: $newTitle)
            Button(CoreText.cancel, role: .cancel) { newTitle = "" }
            Button(CoreText.make) { make() }
        }
        .onChange(of: picker.message) { _, message in
            if let message { VoiceOver.announce(message) }
        }
    }

    private func row(_ cue: Cue) -> some View {
        let isSelected = cue.id == picker.selectedId
        return Button {
            picker.select(cue.id)
            onSelect(cue.id)
        } label: {
            HStack {
                Label {
                    Text(cue.title).foregroundStyle(.white)
                } icon: {
                    Image(systemName: cue.iconName).foregroundStyle(VoyageStyle.sea)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .fontWeight(.bold)
                        .foregroundStyle(VoyageStyle.gold)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: CoreText.moveUp) { Task { await picker.moveUp(cue.id) } }
        .accessibilityAction(named: CoreText.moveDown) { Task { await picker.moveDown(cue.id) } }
        .accessibilityIdentifier("cue.row")
    }

    private func make() {
        let title = newTitle
        newTitle = ""
        Task {
            guard case .selected(let cue) = await picker.make(title) else { return }
            onSelect(cue.id)
            VoiceOver.announce(CoreText.cueSelected(cue.title))
        }
    }
}
