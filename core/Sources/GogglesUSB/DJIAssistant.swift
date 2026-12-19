// DJI Assistant 2 and this program never work with the goggles at the same time.
// Ported from orchestrator/winpnp.py (dji_assistant_processes). Part of Shramko Goggles Link (AGPL-3.0-or-later).

/// Assistant may be updating the goggles' firmware, and an update that is cut off can leave them unusable. This program only looks
/// whether it runs: it never closes or ends it.
enum DJIAssistant {
    /// These can show Assistant's window, so they count from any folder.
    private static let windows = ["dji assistant 2.exe", "djibrowser.exe"]
    /// Other DJI programs have these too.
    private static let services = ["djiservice.exe", "djiservicecore.exe"]

    /// - Parameters:
    ///   - programs: the names of everything that runs, nil when the list could not be read.
    ///   - path: the full path of the program at this place of the list, nil when Windows does not tell.
    static func check(_ programs: [String]?, path: (Int) -> String?) throws(USBError) {
        guard let programs else {
            throw .assistantRuns("Could not check whether DJI Assistant 2 is running. Close it if it is open, then start again.")
        }
        let running = programs.enumerated().filter { i, name in
            let name = name.lowercased()
            if windows.contains(name) { return true }
            return services.contains(name) && path(i)?.lowercased().contains("assistant") != false
        }
        guard !running.isEmpty else { return }
        // Never the folder: it may hold the user's name.
        let names = Dictionary(running.map { ($0.element.lowercased(), $0.element) }, uniquingKeysWith: { one, _ in one })
        throw .assistantRuns("DJI Assistant 2 is open, so this program does not touch the goggles.\n"
                             + "  If it is updating firmware, let the update finish first: cutting it off can leave the goggles unusable.\n"
                             + "  Then close DJI Assistant 2 and start again.\n"
                             + "  Running now: \(names.sorted { $0.key < $1.key }.map(\.value).joined(separator: ", "))")
    }
}
