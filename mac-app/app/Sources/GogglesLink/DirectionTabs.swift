import SwiftUI

/// The two directions the project works on. The first is what the app does today.
enum Direction: Hashable {
    case toGoggles, fromGoggles
}

/// The switch at the top of the window.
struct DirectionTabs: View {
    @Binding var selection: Direction

    private static let height: CGFloat = 28

    var body: some View {
        HStack(spacing: 4) {
            tab(.toGoggles) {
                Text("Mac → goggles")
            }
            tab(.fromGoggles) {
                Text("Goggles → Mac")
                Badge(text: "beta", tint: .orange)
            }
        }
        .padding(3)
        .background(Theme.chipFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Direction")
    }

    private func tab(_ direction: Direction, @ViewBuilder label: () -> some View) -> some View {
        let isSelected = selection == direction
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Button {
            selection = direction
        } label: {
            HStack(spacing: 6, content: label)
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: Self.height)
                .background(isSelected ? Theme.chosenTab : Color.clear, in: shape)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A small word in a capsule.
struct Badge: View {
    let text: LocalizedStringKey
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: Capsule())
            .fixedSize()
    }
}
