import SwiftUI

/// The short tutorial of the first start: how to plug in the goggles so that they answer.
/// Opens again from the "more" menu. The line at the bottom shows live whether the Mac sees them.
struct ConnectGuideView: View {
    let isConnected: Bool
    let onClose: () -> Void

    private static let width: CGFloat = 460
    private static let numberSize: CGFloat = 24
    private static let lightSize: CGFloat = 9

    private static let steps: [(title: String, detail: String)] = [
        (String(localized: "Quit DJI Assistant 2"),
         String(localized: """
            Close browser tabs that talk to the goggles too. They hold the USB connection, \
            and the goggles then do not answer.
            """)),
        (String(localized: "Plug in the cable first"),
         String(localized: """
            Best is a USB-A to USB-C data cable with a USB-A adapter on the Mac. Through USB-C on both \
            ends the goggles can take the Mac for a phone, and the Mac then loses them. \
            Cables that only charge do not work.
            """)),
        (String(localized: "Then switch the goggles on"),
         String(localized: "Wait until they show the DJI screen. The light on the app icon must then be green.")),
        (String(localized: "Click Connect"),
         String(localized: """
            Setup takes about 20 seconds. Leave the goggles' buttons alone meanwhile. \
            The Mac screen then appears in the goggles.
            """)),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Connect your goggles").font(Theme.headline)
            ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 12) {
                    Text(verbatim: String(index + 1))
                        .font(.system(.callout, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.background)
                        .frame(width: Self.numberSize, height: Self.numberSize)
                        .background(Theme.ink, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).font(.body.weight(.semibold))
                        Text(step.detail).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 10) {
                status
                Spacer()
                Button("Got it", action: onClose)
                    .buttonStyle(ActionButtonStyle(fill: Theme.ink))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(width: Self.width)
        .background(Theme.background)
    }

    private var status: some View {
        HStack(spacing: 8) {
            Circle().fill(isConnected ? Color.green : Color.red)
                .frame(width: Self.lightSize, height: Self.lightSize)
                .accessibilityHidden(true)
            Text(isConnected ? "Goggles connected" : "Goggles not connected")
                .font(.callout).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
