import GogglesLinkCore
import SwiftUI

/// In place of the choices while the goggles show something that follows the head: 360° films or a screen fixed
/// in space. What is changed here happens in the goggles at once.
struct HeadControls: View {
    let model: AppModel
    @State private var isPaused = false

    private static let skip = 10
    private static let angleStep = 10.0, sizeStep = 5.0

    private var isFilm: Bool { model.settings.showsFilm }

    var body: some View {
        HStack(spacing: 8) {
            button("Front is where I look now", "scope") { model.send(.recenter) }
            if model.settings.source == .film {     // a website has its own buttons
                button("Back 10 seconds", "gobackward.10") { model.send(.skip(-Self.skip)) }
                button(isPaused ? "Play" : "Pause", isPaused ? "play.fill" : "pause.fill") {
                    isPaused.toggle()
                    model.send(isPaused ? .pause : .play)
                }
                button("Forward 10 seconds", "goforward.10") { model.send(.skip(Self.skip)) }
            }
            if isFilm || model.settings.showsScreen {
                button(isFilm ? "See more of the film" : "Smaller", "minus.magnifyingglass") { resize(-1) }
                button(isFilm ? "See less, but larger" : "Larger", "plus.magnifyingglass") { resize(1) }
            }
        }
    }

    private func resize(_ direction: Double) {
        if isFilm {     // a narrower view shows the film larger
            model.update(model.settings.with(filmAngle: model.settings.filmAngle - direction * Self.angleStep))
            model.send(.angle(model.settings.filmAngle))
        } else {
            model.update(model.settings.with(spaceSize: model.settings.spaceSize + direction * Self.sizeStep))
            model.send(.size(model.settings.spaceSize))
        }
    }

    private func button(_ label: LocalizedStringKey, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { ChipLabel(symbol: symbol, showsChevron: false) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .help(label)
    }
}
