import GogglesLinkCore
import SwiftUI
import UniformTypeIdentifiers

/// The choices under the picture, as chips: what is shown, how it is framed, how far it is zoomed,
/// and a chip for the rarely needed settings. Every change makes a new StreamSettings value and
/// hands it to the model.
struct SettingChips: View {
    let model: AppModel
    @State private var showsAdvanced = false
    @State private var choosesFilm = false

    private static let zoomSteps: [Double] = [1, 1.25, 1.5, 2, 2.5, 3]
    private static let sourceWidth: CGFloat = 120

    var body: some View {
        HStack(spacing: 8) {
            sourceChip
            if model.settings.showsScreen {
                framingChip
                zoomChip
            }
            Button {
                showsAdvanced.toggle()
            } label: {
                ChipLabel(symbol: "slider.horizontal.3", showsChevron: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Advanced")
            .help("Advanced")
            .popover(isPresented: $showsAdvanced, arrowEdge: .bottom) {
                AdvancedSettings(model: model)
            }
        }
        .fileImporter(isPresented: $choosesFilm, allowedContentTypes: [.movie]) { chosen in
            if case .success(let file) = chosen { model.update(model.settings.with(film: file.path)) }
        }
    }

    private var sourceChip: some View {
        chip(symbol: sourceSymbol, text: sourceName, label: "Source", maxTextWidth: Self.sourceWidth) {
            Section("Screen") {
                ForEach(model.displays) { display in
                    Toggle(display.label, isOn: selection(isOn: isShowing(display)) {
                        model.settings.with(source: .desktop).with(displayIndex: display.index)
                    })
                }
            }
            if model.canShowWindows, !model.windows.isEmpty {
                Section("Window") {
                    ForEach(model.windows) { window in
                        Toggle(window.label, isOn: selection(isOn: isShowing(window)) {
                            model.settings.with(windowID: window.id)
                        })
                    }
                }
            }
            if model.canFollowHead {
                Section("360° film") {
                    if model.hasFilm {
                        Toggle(model.filmName, isOn: selection(isOn: model.settings.source == .film) {
                            model.settings.with(source: .film)
                        })
                    }
                    Button("Choose a film…") { choosesFilm = true }
                }
                Section("360° website") {
                    ForEach(StreamSettings.Website.allCases, id: \.self) { website in
                        Toggle(website.label, isOn: selection(isOn: isShowing(website)) { model.settings.with(website: website) })
                    }
                }
            }
            Toggle("Test picture", isOn: selection(isOn: model.settings.source == .test) {
                model.settings.with(source: .test)
            })
        }
    }

    private var framingChip: some View {
        chip(symbol: "aspectratio", text: framingName, label: "Framing") {
            Picker("Framing", selection: model.binding(\.picture, StreamSettings.with(picture:))) {
                Text("Whole screen").tag(StreamSettings.Picture.fit)
                Text("Fill goggles").tag(StreamSettings.Picture.fill)
            }
            .pickerStyle(.inline).labelsHidden()
            if model.canFollowHead {
                Toggle("Fixed in space", isOn: model.binding(\.isFixedInSpace, StreamSettings.with(isFixedInSpace:)))
            }
        }
    }

    private var zoomChip: some View {
        chip(symbol: "plus.magnifyingglass", text: Self.zoomName(model.settings.zoom), label: "Zoom") {
            Picker("Zoom", selection: model.binding(\.zoom, StreamSettings.with(zoom:))) {
                ForEach(Self.zoomSteps, id: \.self) { step in
                    Text(verbatim: Self.zoomName(step)).tag(step)
                }
            }
            .pickerStyle(.inline).labelsHidden()
        }
    }

    private func chip(symbol: String, text: String, label: LocalizedStringKey,
                      maxTextWidth: CGFloat = .infinity, @ViewBuilder items: () -> some View) -> some View {
        Menu(content: items) {
            ChipLabel(symbol: symbol, text: text, maxTextWidth: maxTextWidth)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(label)
    }

    private func isShowing(_ display: DisplayInfo) -> Bool {
        model.settings.source == .desktop && model.settings.displayIndex == display.index
    }

    /// A menu item with a check mark that selects `change` when chosen.
    private func selection(isOn: Bool, _ change: @escaping () -> StreamSettings) -> Binding<Bool> {
        Binding(get: { isOn }, set: { _ in model.update(change()) })
    }

    private func isShowing(_ window: WindowInfo) -> Bool {
        model.settings.source == .window && model.settings.windowID == window.id
    }

    private func isShowing(_ website: StreamSettings.Website) -> Bool {
        model.settings.source == .web && model.settings.website == website
    }

    private var sourceSymbol: String {
        switch model.settings.source {
        case .desktop: return "display"
        case .window: return "macwindow"
        case .film: return "pano"
        case .web: return "globe"
        case .test: return "tv"
        }
    }

    private var sourceName: String {
        switch model.settings.source {
        case .test: return String(localized: "Test picture")
        case .film: return model.hasFilm ? model.filmName : String(localized: "Film not found – choose another")
        case .web: return model.settings.website.label
        case .window where model.isChosenWindowAway: return String(localized: "Window minimised")
        case .window: return model.chosenWindow?.label ?? String(localized: "Window closed – choose another")
        case .desktop: break
        }
        return model.displays.first { $0.index == model.settings.displayIndex }?.name
            ?? String(localized: "Screen \(model.settings.displayIndex + 1) (not connected)")
    }

    private var framingName: String {
        model.settings.isFixedInSpace ? String(localized: "Fixed in space") : model.settings.picture == .fit ? String(localized: "Whole screen") : String(localized: "Fill goggles")
    }

    private static func zoomName(_ zoom: Double) -> String {
        zoom.formatted(.number.precision(.fractionLength(0...2))) + "×"
    }
}

/// The settings most people never touch, in a popover.
private struct AdvancedSettings: View {
    let model: AppModel

    private static let bitrateStep = 5
    private static let panStep = 0.05
    private static let width: CGFloat = 400

    var body: some View {
        let frame = model.pictureFrame
        Form {
            Picker("Frame rate", selection: model.binding(\.frameRate, StreamSettings.with(frameRate:))) {
                Text("Automatic").tag(StreamSettings.FrameRate.automatic)
                Text(verbatim: "50 fps").tag(StreamSettings.FrameRate.fps50)
                Text(verbatim: "100 fps").tag(StreamSettings.FrameRate.fps100)
            }
            Picker("Optimize for", selection: model.binding(\.preset, StreamSettings.with(preset:))) {
                Text("Automatic").tag(StreamSettings.Preset.automatic)
                Text("Low latency").tag(StreamSettings.Preset.latency)
                Text("High frame rate").tag(StreamSettings.Preset.fps)
                Text("Picture quality").tag(StreamSettings.Preset.quality)
            }
            Picker("Encoder", selection: model.binding(\.encoder, StreamSettings.with(encoder:))) {
                Text("Automatic").tag(StreamSettings.Encoder.automatic)
                Text("Apple hardware (VideoToolbox)").tag(StreamSettings.Encoder.videoToolbox)
                Text("CPU (x264)").tag(StreamSettings.Encoder.x264)
            }
            .disabled(model.settings.source == .window)     // one window: always the app's own capture
            Stepper("Bitrate: \(model.settings.megabits) Mbit/s",
                    value: model.binding(\.megabits, StreamSettings.with(megabits:)),
                    in: StreamSettings.bitrateRange, step: Self.bitrateStep)
            if model.canShowWindows, model.settings.showsScreen {
                Toggle("Show frame rate in the goggles",
                       isOn: model.binding(\.showsFrameRate, StreamSettings.with(showsFrameRate:)))
            }
            if model.settings.showsFilm {
                Stepper("View: \(Int(model.settings.filmAngle))° of the film",
                        value: model.binding(\.filmAngle, StreamSettings.with(filmAngle:)), in: StreamSettings.filmAngleRange, step: 10)
            }
            if model.settings.showsScreen, model.settings.isFixedInSpace {
                Stepper("Screen in space: \(Int(model.settings.spaceSize))° wide",
                        value: model.binding(\.spaceSize, StreamSettings.with(spaceSize:)), in: StreamSettings.spaceSizeRange, step: 5)
                Slider(value: model.binding(\.spaceCurve, StreamSettings.with(spaceCurve:)), in: StreamSettings.spaceCurveRange) {
                    Text("Curve")
                } minimumValueLabel: {
                    Text("flat").font(.caption).foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Text("round").font(.caption).foregroundStyle(.secondary)
                }
            }
            if model.settings.showsScreen, frame.canMoveHorizontally {
                position("Position ↔", \.panX, StreamSettings.with(panX:), low: "left", high: "right")
            }
            if model.settings.showsScreen, frame.canMoveVertically {
                position("Position ↕", \.panY, StreamSettings.with(panY:), low: "top", high: "bottom")
            }
            Button("Reset to defaults") {
                model.update(StreamSettings(source: model.settings.source,
                                            displayIndex: model.settings.displayIndex, film: model.settings.film,
                                            isFixedInSpace: model.settings.isFixedInSpace))
            }
        }
        .formStyle(.grouped)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func position(_ title: LocalizedStringKey, _ keyPath: KeyPath<StreamSettings, Double>,
                          _ change: @escaping (StreamSettings) -> (Double) -> StreamSettings,
                          low: LocalizedStringKey, high: LocalizedStringKey) -> some View {
        Slider(value: model.binding(keyPath, change), in: StreamSettings.panRange, step: Self.panStep) {
            Text(title)
        } minimumValueLabel: {
            Text(low).font(.caption).foregroundStyle(.secondary)
        } maximumValueLabel: {
            Text(high).font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension AppModel {
    /// A binding to one stream setting: reading gives the stored value, writing stores a new
    /// StreamSettings made by `change`.
    func binding<Value>(_ keyPath: KeyPath<StreamSettings, Value>,
                        _ change: @escaping (StreamSettings) -> (Value) -> StreamSettings) -> Binding<Value> {
        Binding(get: { self.settings[keyPath: keyPath] },
                set: { self.update(change(self.settings)($0)) })
    }
}
