// DJI's "Share Liveview to Mobile Device via Wi-Fi" tile switched via /system/bin/test_binder in service mode.
// Safety: ONLY four literal command strings are ever sent, and menu items 8 & 9 are verified before sending either
// (item 5 formats storage). Restores the tile on close ONLY if this session switched it on.
// Ported from gui/recv/share_switch.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesDeploy

public final class ShareSwitch: @unchecked Sendable {
    public static let menuCommand = "(sleep 1; echo x) | /system/bin/test_binder"
    public static let readCommand = "(echo 9; echo \"liveview_wifi_share_enable_state 1\"; sleep 1; echo x) | /system/bin/test_binder"
    public static let onCommand = "(echo 8; echo \"liveview_wifi_share_enable_state 1 1\"; sleep 2; echo x) | /system/bin/test_binder"
    public static let offCommand = "(echo 8; echo \"liveview_wifi_share_enable_state 1 0\"; sleep 2; echo x) | /system/bin/test_binder"
    public static let allowedCommands: Set<String> = [menuCommand, readCommand, onCommand, offCommand]
    public static let timeoutSeconds = 10.0

    private static let setOK = "cmd excute succeed" // DJI's spelling

    private let shell: any GogglesShell
    private let log: @Sendable (String) -> Void
    public private(set) var switched = false

    public init(shell: any GogglesShell, log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.shell = shell
        self.log = log
    }

    private func send(_ command: String) -> String {
        precondition(Self.allowedCommands.contains(command), "refused non-allowlisted test_binder command")
        do {
            return try shell.run(command, timeout: Self.timeoutSeconds)
        } catch {
            return "adb failed: \(error)"
        }
    }

    /// Parses test_binder's menu table and checks that "8 : Set parameter" and "9 : Get parameter" each appear once.
    public static func menuIsValid(_ text: String) -> Bool {
        var found: [String: [String]] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let m = trimmed.wholeMatch(of: /^([A-Za-z0-9_])\s*:\s*(.*)$/) else { continue }
            let key = String(m.1)
            let label = String(m.2).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            found[key, default: []].append(label)
        }
        return found["8"] == ["Set parameter"] && found["9"] == ["Get parameter"]
    }

    public static func parseState(_ text: String) -> Bool? {
        guard let m = text.firstMatch(of: /get param succeed: valInt -?\d+ valBool ([01])\b/) else { return nil }
        return m.1 == "1"
    }

    /// Switches the share tile on if currently off; sets `switched = true` only when confirmed on.
    @discardableResult
    public func switchOn() -> Bool {
        let menu = send(Self.menuCommand)
        guard Self.menuIsValid(menu) else {
            log("share switch: test_binder menu did not match expected items 8/9; leaving tile unchanged.")
            return false
        }
        let beforeOut = send(Self.readCommand)
        guard let before = Self.parseState(beforeOut) else {
            log("share switch: could not read current tile state; leaving tile unchanged.")
            return false
        }
        if before {
            log("share switch: tile was already on.")
            return true
        }
        let setOut = send(Self.onCommand)
        guard setOut.contains(Self.setOK) else {
            log("share switch: failed to switch tile on.")
            return false
        }
        let afterOut = send(Self.readCommand)
        guard Self.parseState(afterOut) == true else {
            log("share switch: tile did not confirm on after set.")
            return false
        }
        switched = true
        log("share switch: switched tile on (will restore on stop).")
        return true
    }

    /// Restores the tile back off ONLY if `switchOn()` switched it on.
    public func switchBack() {
        guard switched else { return }
        switched = false
        let menu = send(Self.menuCommand)
        guard Self.menuIsValid(menu) else {
            log("share switch: menu check failed during restore; leaving tile.")
            return
        }
        let out = send(Self.offCommand)
        if out.contains(Self.setOK) {
            log("share switch: restored tile back off.")
        } else {
            log("share switch: restore off did not confirm.")
        }
    }
}
