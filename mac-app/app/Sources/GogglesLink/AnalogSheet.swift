import GogglesAnalog
import GogglesLinkCore
import SwiftUI

/// Interactive Analog FPV panel backed directly by `GogglesAnalog` (`AnalogController`) in Swift.
struct AnalogSheet: View {
    @Bindable var model: AnalogModel
    let onStopStream: () -> Void
    let onClose: () -> Void

    private static let width: CGFloat = 520

    init(model: AnalogModel = .preview, onStopStream: @escaping () -> Void = {}, onClose: @escaping () -> Void) {
        self.model = model
        self.onStopStream = onStopStream
        self.onClose = onClose
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                statusPanel
                if let pending = model.pendingConsentAction {
                    consentPanel(for: pending)
                }
                if let news = model.snapshot?.news {
                    newsPanel(news)
                }
                warningBanner
                linksGrid
                SheetDone(onClose: onClose)
            }
            .padding(24)
        }
        .frame(width: Self.width)
        .frame(maxHeight: 680)
        .background(Theme.background)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Analog FPV in your goggles").font(Theme.headline)
            Badge(text: "NEW", tint: Theme.accent)
            Spacer()
            Button("More on GitHub") { model.openMore() }
                .buttonStyle(.borderless)
                .font(.callout)
        }
    }

    private var statusPanel: some View {
        let snap = model.snapshot
        let row = snap?.row
        let copy = AnalogCopy.rowText(for: row?.row ?? "none")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if model.isBusy {
                    ProgressView().controlSize(.small)
                }
                Text(copy.title).font(.headline)
            }
            if let snap, let busyLabel = AnalogCopy.stateLabel(for: snap.state) {
                Text(busyLabel).font(.callout.weight(.medium)).foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(copy.detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let read = snap?.read, read.ok, let fw = read.fwName ?? read.incremental {
                Text("Firmware: \(fw)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let code = model.lastCode ?? snap?.lastCode {
                Text("Status code: \(code)")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if snap?.stillWorking == true {
                Text("Still working on the goggles – please keep the cable connected.")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
            }
            actionRow(row: row)
        }
        .panel(tint: copy.tint)
    }

    @ViewBuilder
    private func actionRow(row: RowDecision?) -> some View {
        let primary = row?.primary
        let secondary = (row?.actions ?? []).filter { $0 != primary }
        HStack(spacing: 8) {
            if model.canCancel {
                Button("Cancel") { model.cancel() }
                    .buttonStyle(ActionButtonStyle(fill: Theme.accent))
            } else if let primary {
                Button(AnalogCopy.actionTitle(for: primary, bootIsOn: model.bootIsOnAtPowerOn)) {
                    model.perform(primary, onStopPCScreen: onStopStream)
                }
                .buttonStyle(ActionButtonStyle(fill: Theme.ink))
                .disabled(model.isBusy)
            } else {
                Button("Check my goggles") { model.check() }
                    .buttonStyle(ActionButtonStyle(fill: Theme.ink))
                    .disabled(model.isBusy)
            }
            ForEach(secondary, id: \.self) { action in
                Button(AnalogCopy.actionTitle(for: action, bootIsOn: model.bootIsOnAtPowerOn)) {
                    model.perform(action, onStopPCScreen: onStopStream)
                }
                .disabled(model.isBusy)
            }
        }
    }

    private func consentPanel(for action: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AnalogCopy.consentTitle(for: action)).font(.headline)
            Text("This modifies the goggles over ADB and sets SELinux permissive while Analog FPV runs. Use on the bench only, at your own risk.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("I understand this is alpha software for bench testing only", isOn: $model.consentChecked)
                .toggleStyle(.checkbox)
            HStack(spacing: 8) {
                Button("Continue") { model.confirmPendingAction() }
                    .buttonStyle(ActionButtonStyle(fill: Theme.accent))
                    .disabled(!model.consentChecked)
                Button("Cancel") { model.dismissConsent() }
            }
        }
        .panel(tint: .orange)
    }

    private func newsPanel(_ news: AnalogNews) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                SectionTitle(text: "Signed release")
                Text(verbatim: news.version).font(.caption.weight(.semibold))
                if let fw = news.fwName {
                    Text(verbatim: "· \(fw)").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let headline = news.headline, !headline.isEmpty {
                Text(verbatim: headline).font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let status = news.statusText, !status.isEmpty {
                Text(verbatim: status).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .panel(padding: 12)
    }

    private var warningBanner: some View {
        Label {
            Text("Do not fly with it. The picture can stop at any moment.")
                .font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
        }
        .panel(tint: .orange, padding: 10)
    }

    private var linksGrid: some View {
        DoorGrid {
            GridRow {
                DoorCard(title: "The project", detail: "What works and what does not", link: .analogProject)
                DoorCard(title: "Tasks", detail: "Everything that is open", link: .analogTasks)
            }
        }
    }
}
