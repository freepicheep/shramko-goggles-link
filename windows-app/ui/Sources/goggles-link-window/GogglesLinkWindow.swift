// The window of Goggles Link for Windows. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import DefaultBackend
import SwiftCrossUI
import WindowLogic

@main
struct GogglesLinkWindow: App {
    @State private var model = WindowModel()

    var body: some Scene {
        // Read here, not only in the view: whether a window may be closed is set when the scene changes, not when a view does.
        WindowGroup(model.run.isRunning ? "Goggles Link (running)" : "Goggles Link") {
            MainView(model: model)
        }
        .defaultSize(width: Look.width, height: 640)
    }
}

enum Look {
    static let width = 520, margin = 20, spacing = 14
    static let card = Color.adaptive(light: Color(white: 0.92), dark: Color(white: 0.18))
    static let quiet = Color.gray
}

extension View {
    /// Wraps instead of being cut off.
    func wrapping() -> some View { fixedSize(horizontal: false, vertical: true) }

    func card() -> some View {
        padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Look.card).cornerRadius(8)
    }
}

struct MainView: View {
    let model: WindowModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.spacing) {
                if model.hasAcceptedTerms {
                    StatusCard(model: model)
                    if let numbers = model.run.numbers {
                        HStack(spacing: 10) {
                            NumberCard(name: "In the goggles", value: numbers.shownFPS, unit: "fps")
                            NumberCard(name: "Sent", value: numbers.sendFPS, unit: "fps")
                            NumberCard(name: "Latency", value: numbers.latencyP50, unit: "ms")
                        }
                    }
                    SettingsView(model: model).disabled(model.run.isRunning)
                    RunButtons(model: model)
                    LogView(lines: model.run.log)
                } else {
                    TermsView(accept: model.acceptTerms)
                }
                Footer()
            }
            .padding(Look.margin)
        }
        .frame(minWidth: 420, minHeight: 360)
        // The goggles are set back first: Stop, then close. If Windows ends the program all the same, the run still stops.
        .windowDismissBehavior(model.run.isRunning ? .disabled : .enabled)
    }
}

private struct TermsView: View {
    let accept: @MainActor @Sendable () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Terms.title).font(.title2).emphasized()
            Text(Terms.intro).wrapping()
            ForEach(Terms.points, id: \.self) { point in
                HStack(alignment: .top, spacing: 8) {
                    Text("•")
                    Text(point).wrapping()
                }
            }
            Text(Terms.end).emphasized().wrapping()
            Button("Understood, continue", action: accept)
        }
    }
}

private struct StatusCard: View {
    let model: WindowModel

    var body: some View {
        let advice = Advice(for: model.run)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if model.run.isRunning && !model.run.isStreaming {
                    ProgressView()
                } else {
                    Circle().fill(colour).frame(width: 10, height: 10)
                }
                Text(advice.title).font(.title3).emphasized()
            }
            if let text = model.run.notice ?? advice.text { Text(text).wrapping() }
            if let device = model.run.device, let name = device.model {
                Text(name + (device.firmware.map { ", firmware \($0)" } ?? "")).font(.caption).foregroundColor(Look.quiet)
            }
        }
        .card()
    }

    private var colour: Color {
        switch model.run.phase {
        case .running: .green
        case .failed: .orange
        case .idle, .finished: .gray
        }
    }
}

private struct NumberCard: View {
    let name: String, value: Double, unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(Int(value.rounded())) \(unit)").font(.title2).emphasized()
            Text(name).font(.caption).foregroundColor(Look.quiet)
        }
        .card()
    }
}

private struct SettingsView: View {
    let model: WindowModel

    /// What a picker shows is the text of its values.
    private struct Rate: Equatable, CustomStringConvertible {
        let fps: Int
        var description: String { "up to \(fps) a second" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Screen").frame(width: 90, alignment: .leading)
                if model.screens.isEmpty {
                    Text("none found").foregroundColor(Look.quiet)
                } else {
                    Picker(of: model.screens.map(\.name), selection: Binding(
                        get: { model.screen?.name },
                        set: { name in model.settings.screen = model.screens.first { $0.name == name }?.id }))
                }
                Button("Look again", action: model.refreshScreens).fixedSize()
            }
            HStack(spacing: 10) {
                Text("Pictures").frame(width: 90, alignment: .leading)
                Picker(of: Settings.rates.map(Rate.init), selection: Binding(
                    get: { Rate(fps: model.settings.fps) },
                    set: { if let rate = $0 { model.settings.fps = rate.fps } }))
            }
            HStack(spacing: 10) {
                Text("Bitrate").frame(width: 90, alignment: .leading)
                Slider(value: Binding(get: { model.settings.megabits }, set: { model.settings.megabits = $0.rounded() }),
                       in: Settings.megabitRange)
                Text("\(Int(model.settings.megabits)) Mbit/s").frame(width: 80, alignment: .trailing)
            }
            Toggle("Send the head pose to opentrack (UDP port 4242)", isOn: Binding(
                get: { model.settings.sendsPose }, set: { model.settings.sendsPose = $0 }))
                .toggleStyle(.checkbox)
        }
    }
}

private struct RunButtons: View {
    let model: WindowModel
    @State private var asksToUninstall = false

    var body: some View {
        HStack(spacing: 10) {
            if model.run.isRunning {
                Button("Stop", action: model.stop).disabled(!model.run.canStop)
            } else {
                Button("Connect", action: model.startStream).disabled(!model.canStart)
            }
            Spacer()
            Button("Remove the receiver from the goggles…") { asksToUninstall = true }.disabled(!model.canStart)
        }
        .alert("Remove the receiver? The goggles must be connected and switched on.", isPresented: $asksToUninstall) {
            Button("Remove", action: model.uninstall)
            Button("Cancel") {}
        }
    }
}

private struct LogView: View {
    let lines: [String]
    @State private var isOpen = false
    /// The window gets slow with more; the file has all of them.
    private static let shown = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(isOpen ? "Hide the log" : "Show the log") { isOpen.toggle() }.buttonStyle(.borderless)
            if isOpen {
                ScrollView {
                    Text(lines.isEmpty ? "Nothing yet." : lines.suffix(Self.shown).joined(separator: "\n"))
                        .font(.caption).fontDesign(.monospaced).textSelectionEnabled().wrapping().card()
                }
                .frame(height: 200)
                Text("Every run is also in %LOCALAPPDATA%\\ShramkoGogglesLink\\logs.").font(.caption).foregroundColor(Look.quiet)
            }
        }
    }
}

/// Origin and licence: the notice the AGPL asks a program to show.
private struct Footer: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack(spacing: 8) {
                Button("Shramko Goggles Link") { openURL(Project.page) }.buttonStyle(.borderless)
                Text("AGPL-3.0, no warranty. Not made or supported by DJI.").foregroundColor(Look.quiet)
            }
            .font(.caption)
        }
    }
}
