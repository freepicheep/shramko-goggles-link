// The window of Goggles Link for Windows. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import DefaultBackend
import SwiftCrossUI
import WindowLogic

@main
struct GogglesLinkWindow: App {
    @State private var model = WindowModel()

    var body: some Scene {
        // Read here, not only in the view: whether a window may be closed is set when the scene changes, not when a view does.
        let busy = model.run.isRunning || model.analog.isBusy
        WindowGroup(busy ? "Goggles Link (running)" : "Goggles Link") {
            MainView(model: model)
        }
        .defaultSize(width: Look.width, height: 740)
    }
}

enum Look {
    static let width = 560, margin = 20, spacing = 14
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
                TopLanguageBar(model: model)
                if !model.support.updateBannerLines.isEmpty {
                    UpdateBannerView(model: model)
                }
                if model.hasAcceptedTerms {
                    StatusCard(model: model)
                    if let numbers = model.run.numbers {
                        HStack(spacing: 10) {
                            NumberCard(name: "In the goggles", value: numbers.shownFPS, unit: "fps")
                            NumberCard(name: "Sent", value: numbers.sendFPS, unit: "fps")
                            NumberCard(name: "Latency", value: numbers.latencyP50, unit: "ms")
                        }
                    }
                    SettingsView(model: model).disabled(model.run.isRunning || model.analog.isBusy)
                    RunButtons(model: model)
                    if let gate = model.analog.pcScreenGateMessage, model.settings.mode != .bridge {
                        Text(gate).font(.caption).foregroundColor(.orange).wrapping()
                    }
                    AnalogSection(model: model)
                    ReportSection(model: model)
                    CommunitySection(model: model)
                    N3Section(model: model)
                    LogView(lines: model.run.log)
                } else {
                    TermsView(accept: model.acceptTerms)
                }
                Footer(model: model)
            }
            .padding(Look.margin)
        }
        .frame(minWidth: 440, minHeight: 380)
        // The goggles are set back first: Stop, then close. If Windows ends the program all the same, the run still stops.
        .windowDismissBehavior((model.run.isRunning || model.analog.isBusy) ? .disabled : .enabled)
    }
}

private struct TopLanguageBar: View {
    let model: WindowModel

    var body: some View {
        HStack(spacing: 10) {
            Text(model.t("shell.language", fallback: "Language")).font(.caption).foregroundColor(Look.quiet)
            Picker(of: model.support.languages, selection: Binding(
                get: { model.support.currentLanguageChoice },
                set: { if let choice = $0 { model.settings.languageCode = choice.code } }
            ))
            Spacer()
            Button("Check updates") { model.support.checkForUpdatesNow() }
                .buttonStyle(.borderless)
                .font(.caption)
        }
    }
}

private struct UpdateBannerView: View {
    let model: WindowModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.support.isSafetyUpdate ? "Safety Update Available" : "Update Available")
                .font(.title3)
                .emphasized()
                .foregroundColor(model.support.isSafetyUpdate ? .orange : .blue)
            ForEach(model.support.updateBannerLines, id: \.self) { line in
                Text(line).font(.caption).wrapping()
            }
        }
        .card()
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
            if !model.support.updateStatusText.isEmpty {
                Text(model.support.updateStatusText).font(.caption).foregroundColor(Look.quiet)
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

    private struct Rate: Equatable, CustomStringConvertible {
        let fps: Int
        var description: String { "up to \(fps) a second" }
    }

    var body: some View {
        let rates = model.settings.mode == .bridge ? Settings.bridgeRates : Settings.rates
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Mode").frame(width: 90, alignment: .leading)
                Picker(of: StreamMode.allCases, selection: Binding(
                    get: { model.settings.mode },
                    set: { if let m = $0 { model.settings.mode = m } }
                ))
            }

            if model.settings.mode == .phone {
                HStack(spacing: 10) {
                    Text("Bind IP").frame(width: 90, alignment: .leading)
                    TextField("127.0.0.1 or local IPv4", text: Binding(
                        get: { model.settings.phoneBind },
                        set: { model.settings.phoneBind = $0 }
                    ))
                }
                HStack(spacing: 10) {
                    Text("Pairing code").frame(width: 90, alignment: .leading)
                    TextField("Shared code", text: Binding(
                        get: { model.settings.phoneCode },
                        set: { model.settings.phoneCode = $0 }
                    ))
                }
            } else {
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
                if model.settings.mode == .goggles3 {
                    HStack(spacing: 10) {
                        Text("Window").frame(width: 90, alignment: .leading)
                        let choices = ["Entire screen"] + model.windows.map(\.title)
                        Picker(of: choices, selection: Binding(
                            get: { model.settings.windowTitle ?? "Entire screen" },
                            set: { picked in
                                model.settings.windowTitle = (picked == nil || picked == "Entire screen") ? nil : picked
                            }
                        ))
                        Button("Refresh", action: model.refreshWindows).fixedSize()
                    }
                }
            }

            HStack(spacing: 10) {
                Text("Pictures").frame(width: 90, alignment: .leading)
                Picker(of: rates.map(Rate.init), selection: Binding(
                    get: { Rate(fps: rates.contains(model.settings.fps) ? model.settings.fps : rates[0]) },
                    set: { if let rate = $0 { model.settings.fps = rate.fps } }))
            }
            HStack(spacing: 10) {
                Text("Bitrate").frame(width: 90, alignment: .leading)
                Slider(value: Binding(get: { model.settings.megabits }, set: { model.settings.megabits = $0.rounded() }),
                       in: Settings.megabitRange)
                Text("\(Int(model.settings.megabits)) Mbit/s").frame(width: 80, alignment: .trailing)
            }

            if model.settings.mode == .goggles3 {
                HStack(spacing: 10) {
                    Text("Zoom").frame(width: 90, alignment: .leading)
                    Slider(value: Binding(get: { model.settings.zoom }, set: { model.settings.zoom = ($0 * 10).rounded() / 10 }),
                           in: Settings.zoomRange)
                    let tenths = Int((model.settings.zoom * 10).rounded())
                    Text("\(tenths / 10).\(tenths % 10)x").frame(width: 50, alignment: .trailing)
                }
                HStack(spacing: 10) {
                    Text("Dim still").frame(width: 90, alignment: .leading)
                    Slider(value: Binding(get: { model.settings.dimStillMinutes }, set: { model.settings.dimStillMinutes = $0.rounded() }),
                           in: Settings.dimRange)
                    Text(model.settings.dimStillMinutes == 0 ? "Off" : "\(Int(model.settings.dimStillMinutes)) min")
                        .frame(width: 60, alignment: .trailing)
                }
                Toggle("Send the head pose to opentrack (UDP port 4242)", isOn: Binding(
                    get: { model.settings.sendsPose }, set: { model.settings.sendsPose = $0 }))
                    .toggleStyle(.checkbox)
            }

            if model.settings.mode == .bridge {
                Toggle("Allow experimental DJI Goggles 2 (not needed for DJI Goggles Integra)", isOn: Binding(
                    get: { model.settings.goggles2Consent }, set: { model.settings.goggles2Consent = $0 }))
                    .toggleStyle(.checkbox)
            }
        }
    }
}

private struct RunButtons: View {
    let model: WindowModel
    @State private var asksToUninstall = false

    var body: some View {
        HStack(spacing: 10) {
            if model.run.isRunning {
                Button(model.t("shell.stop", fallback: "Stop"), action: model.stop).disabled(!model.run.canStop)
            } else {
                Button(model.t("shell.start", fallback: "Connect"), action: model.startStream).disabled(!model.canStart)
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

private struct AnalogSection: View {
    let model: WindowModel
    @Environment(\.openURL) private var openURL
    @State private var isOpen = false

    var body: some View {
        let analog = model.analog
        VStack(alignment: .leading, spacing: 8) {
            Button(isOpen ? "Hide Analog FPV (alpha)" : model.t("shell.analog_button", fallback: "Analog FPV (alpha)")) {
                isOpen.toggle()
                if isOpen {
                    analog.openExternalURL = { openURL($0) }
                    analog.open()
                }
            }
            .buttonStyle(.borderless)

            if isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        if analog.isBusy { ProgressView() }
                        Text(analog.title).font(.title3).emphasized()
                    }
                    Text(analog.detail).wrapping()
                    Text(AnalogWindowModel.alphaNotice).font(.caption).foregroundColor(Look.quiet).wrapping()

                    if let signed = analog.signedSummary {
                        Text(signed).font(.caption).foregroundColor(Look.quiet).wrapping()
                    }
                    if let note = analog.errorNote {
                        Text(note).font(.caption).foregroundColor(.orange).wrapping()
                    }

                    if let consentTitle = analog.pendingConsentTitle {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(consentTitle).emphasized()
                            Toggle(AnalogWindowModel.consentSummary, isOn: Binding(
                                get: { analog.consentChecked },
                                set: { analog.consentChecked = $0 }
                            ))
                            .toggleStyle(.checkbox)
                            HStack(spacing: 8) {
                                Button("Continue") { analog.confirmPendingAction() }
                                    .disabled(!analog.consentChecked || analog.isBusy)
                                Button("Cancel") { analog.dismissConsent() }
                            }
                        }
                    } else {
                        HStack(spacing: 8) {
                            if let primary = analog.primaryAction {
                                Button(primary.title) {
                                    analog.openExternalURL = { openURL($0) }
                                    analog.perform(primary.id, onStopPCScreen: model.stop)
                                }
                                .disabled(analog.isBusy)
                            }
                            ForEach(analog.secondaryActions) { action in
                                Button(action.title) {
                                    analog.openExternalURL = { openURL($0) }
                                    analog.perform(action.id, onStopPCScreen: model.stop)
                                }
                                .disabled(analog.isBusy)
                            }
                            if analog.canCancel {
                                Button("Cancel") { analog.cancel() }
                            }
                        }
                    }

                    Button("More on GitHub") { openURL(AnalogWindowModel.projectURL) }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                .card()
            }
        }
    }
}

private struct ReportSection: View {
    let model: WindowModel
    @State private var isOpen = false

    var body: some View {
        let support = model.support
        VStack(alignment: .leading, spacing: 8) {
            Button(isOpen ? "Hide problem report" : model.t("shell.report_a_problem", fallback: "Report a problem")) {
                isOpen.toggle()
            }
            .buttonStyle(.borderless)

            if isOpen {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sanitized locally before export. Groups 4 and 5 are opt-in only.").font(.caption).foregroundColor(Look.quiet).wrapping()
                    Toggle("1. Run log and picture timeline", isOn: Binding(get: { support.includeRunLog }, set: { support.includeRunLog = $0 }))
                        .toggleStyle(.checkbox)
                    Toggle("2. PC hardware and screens", isOn: Binding(get: { support.includePCInfo }, set: { support.includePCInfo = $0 }))
                        .toggleStyle(.checkbox)
                    Toggle("3. Goggles model and state", isOn: Binding(get: { support.includeGogglesState }, set: { support.includeGogglesState = $0 }))
                        .toggleStyle(.checkbox)
                    Toggle("4. Foreground program when stopped", isOn: Binding(get: { support.includeForegroundApp }, set: { support.includeForegroundApp = $0 }))
                        .toggleStyle(.checkbox)
                    Toggle("5. Personal note or e-mail", isOn: Binding(get: { support.includeNoteAndContact }, set: { support.includeNoteAndContact = $0 }))
                        .toggleStyle(.checkbox)

                    if support.includeNoteAndContact {
                        TextField("What happened?", text: Binding(get: { support.reportNote }, set: { support.reportNote = $0 }))
                        TextField("Optional contact e-mail", text: Binding(get: { support.reportContact }, set: { support.reportContact = $0 }))
                    }

                    HStack(spacing: 8) {
                        Button("Preview") { model.buildReportPreview() }
                        Button("Export sanitized ZIP") { model.exportReportZip() }
                    }
                    if !support.reportExportStatus.isEmpty {
                        Text(support.reportExportStatus).font(.caption).foregroundColor(Look.quiet).wrapping()
                    }
                }
                .card()
            }
        }
    }
}

private struct CommunitySection: View {
    let model: WindowModel
    @Environment(\.openURL) private var openURL
    @State private var isOpen = false

    var body: some View {
        let support = model.support
        VStack(alignment: .leading, spacing: 8) {
            Button(isOpen ? "Hide community" : model.t("shell.community", fallback: "Community")) {
                isOpen.toggle()
            }
            .buttonStyle(.borderless)

            if isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    Text(support.communityAuthorLine).emphasized().wrapping()
                    ForEach(support.communityJoinItems) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            if let url = item.url {
                                Button(item.title) { openURL(url) }.buttonStyle(.borderless)
                            } else {
                                Text(item.title).emphasized()
                            }
                            Text(item.detail).font(.caption).foregroundColor(Look.quiet).wrapping()
                        }
                    }
                    if !support.communityPeople.isEmpty {
                        Text("Contributors (\(support.communityPeople.count)+)").font(.caption).emphasized()
                        ForEach(support.communityPeople.prefix(10)) { person in
                            Text("• \(person.name): \(person.what)").font(.caption).wrapping()
                        }
                    }
                }
                .card()
            }
        }
    }
}

private struct N3Section: View {
    let model: WindowModel
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(isOpen ? "Hide N3 diagnostics" : "DJI Goggles N3 diagnostics (read-only)") {
                isOpen.toggle()
            }
            .buttonStyle(.borderless)

            if isOpen {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.support.n3ConsentText).font(.caption).wrapping()
                    Text(model.support.n3ManualInstructions).font(.caption).fontDesign(.monospaced).wrapping()
                    TextField("Check N3 firmware (e.g. 01.00.0900)", text: Binding(
                        get: { model.support.n3FirmwareInput },
                        set: { model.support.n3FirmwareInput = $0 }
                    ))
                    if !model.support.n3GateResult.isEmpty {
                        Text(model.support.n3GateResult).font(.caption).wrapping()
                    }
                    Divider()
                    Text("Goggles -> PC (beta, DJI Goggles 3)").font(.caption).emphasized()
                    Text(model.support.receiveConsentSummary).font(.caption).foregroundColor(Look.quiet).wrapping()
                }
                .card()
            }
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
    let model: WindowModel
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
