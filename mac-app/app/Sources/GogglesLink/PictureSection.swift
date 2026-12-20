import GogglesLinkCore
import SwiftUI

extension AppModel {
    /// Which part of the chosen screen the goggles show with the current settings.
    var pictureFrame: PictureFrame {
        if settings.source == .window {
            return PictureFrame(screen: .init(width: Double(chosenWindow?.width ?? 0),
                                              height: Double(chosenWindow?.height ?? 0)),
                                settings: settings)
        }
        let display = displays.first { $0.index == settings.displayIndex }
        return PictureFrame(screen: .init(width: Double(display?.width ?? 0),
                                          height: Double(display?.height ?? 0)),
                            settings: settings)
    }

    var filmName: String { (settings.film as NSString).lastPathComponent }

    /// Centres the shown part on this point of the screen (in screen pixels).
    func moveShownPart(toX x: Double, y: Double) {
        let pan = pictureFrame.pan(forCentreAtX: x, y: y)
        update(settings.with(panX: pan.x).with(panY: pan.y))
    }
}

/// The centre of the window: the goggles' 16:9 picture as it will arrive. While a part of the
/// screen is cut off, a small map of the whole screen sits in the corner; click or drag in it
/// moves the shown part.
struct GogglesPreview: View {
    let model: AppModel
    var width = Theme.previewWidth

    private var size: CGSize { CGSize(width: width, height: (width * 9 / 16).rounded()) }
    private static let corner: CGFloat = 10
    private static let mapInset: CGFloat = 10

    var body: some View {
        let frame = model.pictureFrame
        let outline = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                Color.black
                if model.settings.source == .test {
                    TestCard()
                } else if model.settings.source == .film {
                    FilmCard(symbol: "pano", name: model.filmName)
                } else if model.settings.source == .web {
                    FilmCard(symbol: "globe", name: model.settings.website.label)
                } else {
                    ShownPart(frame: frame, box: size)
                        .frame(width: size.width, height: size.height)
                    if frame.canMoveHorizontally || frame.canMoveVertically {
                        ScreenMap(frame: frame, onMove: model.moveShownPart)
                            .padding(Self.mapInset)
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(outline)
            .overlay(outline.strokeBorder(Theme.hairline))
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("In the goggles")
            Text(summary(frame))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func summary(_ frame: PictureFrame) -> String {
        guard model.settings.source != .test else {
            return String(localized: "A moving test picture – needs no permission, good for a first try.")
        }
        guard model.settings.source != .film else {
            return String(localized: "Turn your head to look around in the film. The sound plays on the Mac.")
        }
        guard model.settings.source != .web else {
            return String(localized: "Opens a window with the website. Play a 360° film there and turn your head. Leave the window uncovered.")
        }
        guard !model.settings.isFixedInSpace else {
            return String(localized: "The screen hangs in space: it stays where it is when you turn your head.")
        }
        let shown = "\(Int(frame.visible.width.rounded())) × \(Int(frame.visible.height.rounded()))"
        let whole = "\(Int(frame.screen.width)) × \(Int(frame.screen.height))"
        let part = frame.canMoveHorizontally || frame.canMoveVertically
            ? String(localized: "The goggles show \(shown) of \(whole) pixels – move the part in the preview.")
            : String(localized: "The goggles show the whole screen (\(whole)).")
        let bars = frame.hasBars ? String(localized: "With black bars, because the shape is not 16:9.") : nil
        return [part, bars].compactMap { $0 }.joined(separator: " ")
    }
}

/// A stand-in for whatever is on the screen: a wallpaper with a menu bar, two windows and a dock.
/// Drawn in fractions of its size, so the same picture can be shown whole or cut.
private struct ScreenArt: View {
    private static let windows: [CGRect] = [CGRect(x: 0.08, y: 0.16, width: 0.42, height: 0.56),
                                            CGRect(x: 0.56, y: 0.26, width: 0.34, height: 0.42)]
    private static let dock = CGRect(x: 0.32, y: 0.88, width: 0.36, height: 0.08)
    private static let menuBar = CGRect(x: 0, y: 0, width: 1, height: 0.045)
    private static let wallpaper = Gradient(colors: [Color(red: 0.36, green: 0.40, blue: 0.46),
                                                     Color(red: 0.62, green: 0.56, blue: 0.52),
                                                     Color(red: 0.86, green: 0.62, blue: 0.48)])

    var body: some View {
        Canvas { context, size in
            func rect(_ unit: CGRect) -> CGRect {
                CGRect(x: unit.minX * size.width, y: unit.minY * size.height,
                       width: unit.width * size.width, height: unit.height * size.height)
            }
            let corner = size.height * 0.03
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Self.wallpaper, startPoint: .zero,
                                               endPoint: CGPoint(x: size.width, y: size.height)))
            context.fill(Path(rect(Self.menuBar)), with: .color(.white.opacity(0.25)))
            for window in Self.windows {
                let frame = rect(window)
                context.fill(Path(roundedRect: frame, cornerRadius: corner), with: .color(.white.opacity(0.92)))
                let title = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height * 0.12)
                context.fill(Path(roundedRect: title, cornerRadius: corner), with: .color(.black.opacity(0.10)))
            }
            context.fill(Path(roundedRect: rect(Self.dock), cornerRadius: corner), with: .color(.white.opacity(0.4)))
        }
        .accessibilityHidden(true)
    }
}

/// The shown part of the screen, fitted into the goggles' picture (`box`), bars included.
private struct ShownPart: View {
    let frame: PictureFrame
    let box: CGSize

    var body: some View {
        let shape = frame.visible.width / frame.visible.height
        let picture = shape > box.width / box.height
            ? CGSize(width: box.width, height: box.width / shape)
            : CGSize(width: box.height * shape, height: box.height)
        let scale = picture.width / frame.visible.width
        ScreenArt()
            .frame(width: frame.screen.width * scale, height: frame.screen.height * scale)
            .offset(x: -frame.visible.x * scale, y: -frame.visible.y * scale)
            .frame(width: picture.width, height: picture.height, alignment: .topLeading)
            .clipped()
    }
}

/// The whole screen, small. Outside the shown part it is dimmed; click or drag moves the part.
private struct ScreenMap: View {
    let frame: PictureFrame
    /// Called with the point of the screen (in screen pixels) the shown part should be centred on.
    let onMove: (Double, Double) -> Void

    private static let maxSize = CGSize(width: 132, height: 72)
    private static let corner: CGFloat = 6

    var body: some View {
        let scale = min(Self.maxSize.width / frame.screen.width, Self.maxSize.height / frame.screen.height)
        let shown = CGRect(x: frame.visible.x * scale, y: frame.visible.y * scale,
                           width: frame.visible.width * scale, height: frame.visible.height * scale)
        let outline = RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
        ScreenArt()
            .overlay {
                Canvas { context, size in
                    let outside = Path { path in
                        path.addRect(CGRect(origin: .zero, size: size))
                        path.addRect(shown)
                    }
                    context.fill(outside, with: .color(.black.opacity(0.6)), style: FillStyle(eoFill: true))
                    context.stroke(Path(roundedRect: shown.insetBy(dx: 1, dy: 1), cornerRadius: 2),
                                   with: .color(.white), lineWidth: 1.5)
                }
            }
            .frame(width: frame.screen.width * scale, height: frame.screen.height * scale)
            .clipShape(outline)
            .overlay(outline.strokeBorder(.white.opacity(0.7), lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                onMove(drag.location.x / scale, drag.location.y / scale)
            })
            .accessibilityElement()
            .accessibilityLabel("Framing preview")
            .help("Click or drag to move the part that is shown")
    }
}

extension StreamSettings.Website {
    var label: String {
        switch self {
        case .youtube: "YouTube"
        case .deovr: "DeoVR"
        case .simulator: String(localized: "FPV simulator")
        }
    }
}

/// What stands in the picture while the source is a film or a website.
private struct FilmCard: View {
    let symbol: String
    let name: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 40, weight: .light))
            Text(name).font(.callout).lineLimit(1).truncationMode(.middle)
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// What stands in the picture while the source is the test picture.
private struct TestCard: View {
    private static let bars: [Color] = [.white, .yellow, .cyan, .green, .pink, .red, .blue]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Self.bars.indices, id: \.self) { index in
                Self.bars[index].opacity(0.75)
            }
        }
        .accessibilityHidden(true)
    }
}
