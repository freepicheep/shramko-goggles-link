import AppKit
import GogglesLinkCore
import SwiftUI

/// The sheets that open over the window.
enum WindowSheet: String, Identifiable {
    case people, analog

    var id: String { rawValue }
}

/// The bottom row of the window, in both tabs: the people, the sister project and the Discord server.
struct CommunityBar: View {
    let model: AppModel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { people; analog; discord }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) { people; discord }
                analog
            }
            VStack(alignment: .leading, spacing: 8) { people; analog; discord }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: Binding(get: { model.sheet }, set: { model.sheet = $0 })) { sheet in
            switch sheet {
            case .people: PeopleSheet(title: model.peopleTitle, community: model.community, onClose: close)
            case .analog: AnalogSheet(model: model.analog, onStopStream: model.stop, onClose: close)
            }
        }
    }

    private var people: some View {
        Button { model.open(.people) } label: {
            ChipFace(symbol: "person.2.fill") {
                Text(verbatim: model.peopleTitle)
            }
        }
        .buttonStyle(.plain)
    }

    private var analog: some View {
        Button { model.open(.analog) } label: {
            ChipFace(symbol: "dot.radiowaves.left.and.right") {
                Text("Analog FPV in your goggles")
                Badge(text: "NEW", tint: Theme.accent)
            }
        }
        .buttonStyle(.plain)
    }

    private var discord: some View {
        Link(destination: ProjectLink.discord.url) {
            ChipFace(symbol: "bubble.left.and.bubble.right.fill") {
                Text("Discord")
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens in your browser")
    }

    private func close() {
        model.sheet = nil
    }
}

/// A card that opens a page of the project.
struct DoorCard: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let link: ProjectLink
    var hint: LocalizedStringKey = "Opens the page on GitHub"

    var body: some View {
        Link(destination: link.url) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title).font(.callout.weight(.semibold)).foregroundStyle(Color.primary)
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .panel(padding: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
    }
}

/// Two columns of doors, each row as high as its tallest door.
struct DoorGrid<Rows: View>: View {
    @ViewBuilder let rows: Rows

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) { rows }
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The bottom of a sheet.
struct SheetDone: View {
    let onClose: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button("Done", action: onClose)
                .buttonStyle(ActionButtonStyle(fill: Theme.ink))
                .keyboardShortcut(.defaultAction)
        }
        .background(QuitStaysPossible())
    }
}

/// An open sheet keeps macOS from quitting the app. These two can be open over a running stream, so Quit and a
/// log-out must still reach the app delegate, which gives the goggles back first.
private struct QuitStaysPossible: NSViewRepresentable {
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.preventsApplicationTerminationWhenModal = false
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}
}
