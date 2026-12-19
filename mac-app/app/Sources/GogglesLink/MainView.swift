import GogglesLinkCore
import SwiftUI

struct MainView: View {
    let model: AppModel
    /// The tab: only what the window shows. A running stream does not know about it.
    @State private var direction: Direction
    @State private var showsUninstallConfirmation = false
    @State private var showsLog = false
    /// How high the window may get; nil = as high as the screen has room for.
    private let mostHeight: CGFloat?

    /// Under the title bar, which is empty but for the three buttons.
    private static let topMargin: CGFloat = 4
    private static let titleBar: CGFloat = 28
    private static let leastHeight: CGFloat = 480
    private static let smallPreview: CGFloat = 400

    init(model: AppModel, direction: Direction = .toGoggles, mostHeight: CGFloat? = nil) {
        self.model = model
        self.mostHeight = mostHeight
        _direction = State(initialValue: direction)
    }

    private var room: CGFloat {
        if let mostHeight { return mostHeight }
        guard let screen = NSScreen.main else { return .infinity }
        return max(screen.visibleFrame.height - Self.titleBar, Self.leastHeight)
    }

    var body: some View {
        // On a small screen the preview shrinks first; then the middle scrolls, resting at its end, where
        // Connect and Stop are. The tabs, the state of the goggles and the bottom row always stay in sight.
        CappedHeight(limit: room) {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                DirectionTabs(selection: $direction)
                switch direction {
                case .toGoggles:
                    header
                    ViewThatFits(in: .vertical) {
                        sendTab()
                        sendTab(previewWidth: Self.smallPreview)
                        scrolling(sendTab(previewWidth: Self.smallPreview)).defaultScrollAnchor(.bottom)
                    }
                case .fromGoggles:
                    ViewThatFits(in: .vertical) {
                        receiveTab
                        scrolling(receiveTab)
                    }
                }
                CommunityBar(model: model)
                AppFooter()
            }
            .padding([.horizontal, .bottom], Theme.margin)
            .padding(.top, Self.topMargin)
            .frame(width: Theme.windowWidth)
        }
        .background(Theme.background.ignoresSafeArea())
        .task(id: model.hasAcceptedTerms) { model.askForScreenRecordingIfNeeded() }
        // One sheet for both: after the notes are accepted its content changes to the tutorial.
        .sheet(isPresented: .constant(!model.hasAcceptedTerms || model.showsConnectGuide)) {
            if model.hasAcceptedTerms {
                ConnectGuideView(isConnected: model.isGogglesConnected, onClose: model.closeConnectGuide)
            } else {
                ConsentView(onAccept: model.acceptTerms)
            }
        }
        .confirmationDialog("Remove receiver from the goggles?", isPresented: $showsUninstallConfirmation) {
            Button("Remove", role: .destructive, action: model.uninstallReceiver)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("""
                Deletes the files Shramko Goggles Link copied (/vendor/natartos) from the goggles. \
                The goggles must be connected and switched on. Afterwards, switch the goggles \
                off and on to leave service mode.
                """)
        }
    }

    /// The scroll bar lies in the margin, so that nothing moves when it is there.
    private func scrolling(_ content: some View) -> some View {
        ScrollView {
            content
                .frame(width: Theme.windowWidth - 2 * Theme.margin)
                .padding(.leading, Theme.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, -Theme.margin)
    }

    private var receiveTab: some View {
        VStack(alignment: .leading, spacing: Theme.spacing) {
            ReceiveTab(isSending: model.snapshot.isStreaming)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            StatusHeader(model: model)
            moreMenu.disabled(model.snapshot.isRunning)
        }
    }

    private func sendTab(previewWidth: CGFloat = Theme.previewWidth) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacing) {
            cards
            composer(previewWidth: previewWidth)
            LogSection(lines: model.snapshot.log, isExpanded: $showsLog)
        }
    }

    @ViewBuilder private var cards: some View {
        if !model.toolchain.isComplete {
            SystemCheckCard(model: model)
        }
        if model.needsScreenRecordingPermission {
            ScreenRecordingCard(model: model)
        }
        if model.isChosenWindowAway {
            WindowAwayCard()
        }
        if case .failed(let problem) = model.snapshot.phase {
            ProblemCard(problem: problem)
        }
        if model.snapshot.isStreaming, let stats = model.snapshot.stats {
            StatsRow(stats: stats, picture: model.snapshot.picture)
                .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    /// The one card of the window: the picture, and under it the choices and the start button.
    private func composer(previewWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            GogglesPreview(model: model, width: previewWidth)
            HStack(spacing: 8) {
                if model.snapshot.isStreaming, model.settings.followsHead {
                    HeadControls(model: model)
                } else {
                    SettingChips(model: model)
                        .disabled(model.snapshot.isRunning)
                }
                Spacer(minLength: 0)
                actionButton.layoutPriority(1)
            }
        }
        .panel(padding: Theme.cardPadding)
    }

    @ViewBuilder private var actionButton: some View {
        if model.snapshot.isRunning {
            Button(action: model.stop) {
                Label("Stop", systemImage: "stop.fill")
            }
            .buttonStyle(ActionButtonStyle(fill: Theme.ink))
            .disabled(!model.snapshot.canStop)
            .keyboardShortcut(".", modifiers: .command)
        } else {
            Button(action: model.startStream) {
                Label("Connect", systemImage: "arrow.up")
            }
            .buttonStyle(ActionButtonStyle(fill: Theme.ink))
            .disabled(!model.canStart)
            .keyboardShortcut(.defaultAction)
        }
    }

    private var moreMenu: some View {
        Menu {
            Button("How to connect the goggles…", action: model.openConnectGuide)
            Divider()
            Button("Remove receiver from the goggles…") { showsUninstallConfirmation = true }
                .disabled(!model.toolchain.isComplete)
            Divider()
            Button(model.peopleTitle) { model.open(.people) }
            Button("Analog FPV in your goggles") { model.open(.analog) }
            Link("Discord", destination: ProjectLink.discord.url)
            Link("Help on GitHub", destination: ProjectLink.macTasks.url)
            if let url = Theme.supportURL {
                Divider()
                Link("Support the project…", destination: url)
            }
        } label: {
            ChipLabel(symbol: "ellipsis", showsChevron: false)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .focusEffectDisabled()
        .accessibilityLabel("More actions")
    }
}

/// As high as its child wants to be, but never higher than `limit`. One height, whatever is offered:
/// the window follows it.
private struct CappedHeight: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let wanted = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: wanted.width, height: min(wanted.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

private struct StatsRow: View {
    let stats: StreamStats
    let picture: PictureInfo?

    var body: some View {
        HStack(spacing: 8) {
            metric(String(localized: "In the goggles"), String(format: "%.0f", stats.shownFPS), unit: "fps")
            metric(String(localized: "Sent"), String(format: "%.0f", stats.sendFPS), unit: "fps")
            metric(String(localized: "Latency (median)"), String(format: "%.0f", stats.latencyP50ms), unit: "ms")
            metric(String(localized: "Latency (p95)"), String(format: "%.0f", stats.latencyP95ms), unit: "ms")
            if let picture {
                metric("Encoder", picture.encoder == "h264_videotoolbox" ? "Apple" : "x264", unit: nil)
            }
        }
    }

    private func metric(_ name: String, _ value: String, unit: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(.title2, design: .rounded).monospacedDigit().weight(.semibold))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: value)
                if let unit {
                    Text(unit).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .panel()
        .accessibilityElement(children: .combine)
    }
}

private struct LogSection: View {
    let lines: [LogLine]
    @Binding var isExpanded: Bool

    private static let height: CGFloat = 180

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .trailing, spacing: 6) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(lines) { line in
                                Text(line.text)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(line.level == .warn ? Color.orange : Color.primary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .id(line.id)
                            }
                        }
                        .padding(6)
                    }
                    .frame(height: Self.height)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onChange(of: lines.last?.id) { _, last in
                        if let last { proxy.scrollTo(last, anchor: .bottom) }
                    }
                }
                Button("Copy log") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(lines.map(\.text).joined(separator: "\n"), forType: .string)
                }
                .controlSize(.small)
                .disabled(lines.isEmpty)
            }
            .padding(.top, 6)
        } label: {
            Label("Log", systemImage: "text.alignleft").foregroundStyle(.secondary)
        }
    }
}

/// Version, origin and licence: the notice the AGPL asks an app to show.
private struct AppFooter: View {
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    private var title: String {
        let name = String(localized: "Shramko Goggles Link")
        return Self.version.map { "\(name) \($0)" } ?? name
    }

    var body: some View {
        HStack(spacing: 4) {
            if let url = Theme.upstreamURL {
                Link(title, destination: url)
            }
            Text(verbatim: "·")
            if let url = Theme.authorURL {
                Link("Mac app by swissgenfpv", destination: url)
            }
            Text("· AGPL-3.0, no warranty")
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
    }
}
