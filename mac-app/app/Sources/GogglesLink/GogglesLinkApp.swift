import AppKit
import GogglesLinkCore
import SwiftUI

@main
struct GogglesLinkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared

    var body: some Scene {
        Window("Shramko Goggles Link", id: WindowID.main) {
            MainView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra {
            MenuBarView(model: model)
        } label: {
            Image(systemName: model.snapshot.isStreaming ? "visionpro.fill" : "visionpro")
        }
    }
}

enum WindowID {
    static let main = "main"
}

/// Quitting while the goggles show our picture: first the checked stop, then the app ends.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let quitTimeout: Duration = .seconds(25)
    private static let quitPoll: Duration = .milliseconds(100)

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let streamRunning = AppModel.shared.snapshot.isRunning
        let analogBusy = AppModel.shared.analog.isBusy
        guard streamRunning || analogBusy else { return .terminateNow }
        if streamRunning { AppModel.shared.stop() }
        Task { @MainActor in
            if analogBusy {
                _ = await AppModel.shared.analog.closeOnQuit(timeout: 5)
            }
            let deadline = ContinuousClock.now + Self.quitTimeout
            while AppModel.shared.snapshot.isRunning, ContinuousClock.now < deadline {
                try? await Task.sleep(for: Self.quitPoll)
            }
            // After a timeout the backend still sees its stdin close and finishes its stop by itself.
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false       // the menu bar item keeps the stream reachable
    }
}
