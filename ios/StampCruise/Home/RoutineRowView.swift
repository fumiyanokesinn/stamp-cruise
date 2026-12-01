import StampCore
import SwiftUI

/// 1 ルーティンの行。担当者ごとにチップと押印の丸の組を縦に並べる（D-041）。
struct RoutineRowView: View {
    let row: HomeRow
    let store: HomeStore

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: row.icon)
                .font(.title3)
                .foregroundStyle(Theme.cyan)
                .frame(width: 32)
                .accessibilityIdentifier("home.routineIcon")

            Text(row.title)
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("home.routineTitle")

            VStack(alignment: .trailing, spacing: 8) {
                ForEach(row.slots, id: \.key) { slot in
                    HStack(spacing: 8) {
                        AssigneeChip(name: slot.memberName)
                        StampButton(
                            label: "\(row.title) \(slot.memberName)",
                            state: store.slotState(slot.key)
                        ) {
                            Task { await store.tap(slot.key) }
                        }
                    }
                }
            }
            // 短い名前が途中で折り返さないよう、担当者の側の幅を先に決める（長いルーティン名は折り返す）
            .layoutPriority(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(Theme.rowFill, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.routineRow")
    }
}

private struct AssigneeChip: View {
    let name: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "person")
                .accessibilityHidden(true)
            Text(name)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("home.assigneeChip")
        }
        .font(.system(.footnote, design: .rounded, weight: .medium))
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
                        .font(.system(size: 24))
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
