import StampCore
import SwiftUI

/// 1 ルーティンの行。担当者ごとにチップと押印の丸の組を縦に並べる（D-041）。
struct RoutineRowView: View {
    let row: HomeRow
    let store: HomeStore
    let tap: (SlotKey) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title3) private var iconWidth: CGFloat = 32

    var body: some View {
        // 大きい文字では横に並べるとルーティン名が潰れるので、名前の下に担当者の組を置く
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 10))

        layout {
            heading
            slots
                // 横並びで短い名前が途中で折り返さないよう、担当者の側の幅を先に決める（長いルーティン名は折り返す）
                .layoutPriority(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(Theme.rowFill, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.routineRow")
    }

    private var heading: some View {
        // 大きい文字ではアイコンも上に置き、名前に行の幅を全部使う
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))

        return layout {
            Image(systemName: RoutineIconCatalog.icon(named: row.icon).name)
                .font(Theme.iconFont(.title3))
                .foregroundStyle(Theme.cyan)
                .frame(width: iconWidth)
                .accessibilityLabel(RoutineIconCatalog.icon(named: row.icon).accessibilityLabel)
                .accessibilityIdentifier("home.routineIcon")

            VStack(alignment: .leading, spacing: 4) {
                Text(row.title)
                    .font(Theme.font(.body))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("home.routineTitle")

                if let timeOfDay = row.timeOfDay {
                    Text(HomeText.routineTime(timeOfDay))
                        .font(Theme.font(.subheadline))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("home.routineTime")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var slots: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(row.slots, id: \.key) { slot in
                HStack(spacing: 8) {
                    AssigneeChip(name: slot.memberName)
                    StampButton(
                        label: "\(row.title) \(slot.memberName)",
                        state: store.slotState(slot.key)
                    ) {
                        tap(slot.key)
                    }
                }
            }
        }
        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, alignment: .trailing)
    }
}

private struct AssigneeChip: View {
    let name: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "person")
                .font(Theme.iconFont(.footnote, weight: .medium))
                .accessibilityHidden(true)
            Text(name)
                .font(Theme.font(.footnote))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home.assigneeChip")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.chipFill, in: .capsule)
    }
}

private struct StampButton: View {
    static let diameter: CGFloat = 48

    let label: String
    let state: SlotState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if state == .stamped {
                    Circle()
                        .fill(Theme.gold.gradient)
                    Image(systemName: "star.fill")
                        .font(Theme.iconFont(size: 24))
                        .foregroundStyle(.white)
                } else {
                    Circle()
                        .strokeBorder(Theme.cyan, lineWidth: 2.5)
                }
            }
            .frame(width: Self.diameter, height: Self.diameter)
            .contentShape(.circle)
            .opacity(state == .sending ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .disabled(state == .sending)
        .accessibilityLabel(label)
        .accessibilityValue(state == .stamped ? HomeText.stampedValue : HomeText.unstampedValue)
        .accessibilityIdentifier("home.stampButton")
    }
}
