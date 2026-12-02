import StampCore
import SwiftUI

/// アイコンをえらぶ画面。押すと選んで戻る。
struct RoutineIconPickerView: View {
    let store: RoutineEditorStore
    let onBack: () -> Void

    @State private var category: RoutineIconCategory?

    private var icons: [RoutineIcon] {
        category.map(RoutineIconCatalog.icons(in:)) ?? RoutineIconCatalog.all
    }

    var body: some View {
        VStack(spacing: 0) {
            RoutineEditorKit.TopBar(
                title: RoutineEditorKit.Label.iconTitle, titleIdentifier: "routine.iconTitle"
            ) {
                RoutineEditorKit.BarButton(
                    title: RoutineEditorKit.Label.back, identifier: "routine.iconBack", action: onBack
                )
            } trailing: {
                // 題を中央に置くための空き
                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollView {
                VStack(spacing: 16) {
                    tabs
                    grid
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    private var tabs: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
            RoutineEditorKit.ChoiceChip(
                title: RoutineEditorKit.Label.all, isSelected: category == nil, identifier: "routine.iconTab"
            ) { category = nil }
            ForEach(RoutineIconCategory.allCases, id: \.self) { item in
                RoutineEditorKit.ChoiceChip(
                    title: item.rawValue, isSelected: category == item, identifier: "routine.iconTab"
                ) { category = item }
            }
        }
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
            ForEach(icons) { icon in
                let isSelected = icon.name == store.icon
                Button {
                    store.setIcon(icon.name)
                    onBack()
                } label: {
                    Image(systemName: icon.name)
                        .font(Theme.iconFont(.title3))
                        .foregroundStyle(Theme.cyan)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(1, contentMode: .fit)
                        .background(Theme.chipFill, in: .rect(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(isSelected ? Theme.gold : .clear, lineWidth: 2.5)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(icon.accessibilityLabel)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("routine.icon")
            }
        }
        .padding(12)
        .glassPanel(cornerRadius: 24)
    }
}
