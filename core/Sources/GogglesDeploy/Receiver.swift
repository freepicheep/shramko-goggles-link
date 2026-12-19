// Installs the Eyepiece receiver on DJI Goggles 3, stops it and removes it. Assumes service mode is on.
//
// Ported from orchestrator/deploy_goggles3.py, which is ported from toolya's natartos install flow
// (grom-labs/toolya cli/src/natartos.rs, selinux.rs, AGPL-3.0). The steps and their order are the Python's:
// the tests replay recordings of it, command for command, including a Stop at every step.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

public final class Receiver: Sendable {
    /// What this session did to the goggles and still owes them.
    struct State: Sendable {
        /// Physical address of the kernel's SELinux state, once it passed every check.
        var selinuxAddress: UInt64?
        /// SELinux was switched to permissive (or adopted as such) and has to go back to enforcing.
        var owesEnforcing = false
        /// An SELinux write did not read back. From here on nothing writes to /dev/mem any more.
        var isBlocked = false
        /// ... because the goggles gave no answer at all, not a wrong one.
        var blockedWithoutAnswer = false
        /// SELinux was permissive from the start, at no address that could be checked.
        var cannotRestore = false
        var receiverStarted = false
        /// /data/local/tmp is closed to the root shell while SELinux is enforcing.
        var folderIsClosed = false
        var folderMode: String?
        /// The folder's own mode, while ours is set.
        var folderModeOwed: String?
        /// SELinux may be permissive and no watchdog of this session watches yet.
        var awaitsWatchdog = false
        var warnedAboutGroup = false
        /// A check for Analog FPV or a charger start refused this run before it wrote anything.
        var refusedUntouched: UntouchedReason?
        /// What this installation began on the goggles, noted before each step.
        var begun: [Step] = []
    }

    enum UntouchedReason: Sendable { case analog, chargerBoot }

    enum Step: String, Sendable {
        case watchdogCopied = "the watchdog file was copied to /data/local/tmp"
        case watchdogStarted = "this session's watchdog was started"
        case vendorWritable = "/vendor was remounted read-write"
        case folderMode = "the mode of /data/local/tmp was changed"
    }

    public struct Options: Sendable {
        /// Search for the SELinux state even on firmware whose address is known (SHRAMKO_SELINUX_SCAN=1).
        public var alwaysSearches = false
        /// The receiver logs its display timing (SHRAMKO_RX_METRICS=1).
        public var logsMetrics = false
        /// Whether this computer ever saw Analog FPV on goggles; decides when their answer is cut short.
        public var analogWasSeen: @Sendable () -> Bool = { false }

        public init() {}
    }

    /// What the goggles still have of ours; decides what closing the app has to do.
    public enum Presence: Sendable {
        case nothing
        case guarded
        /// SELinux is switched and no watchdog watches yet: only a power cycle helps.
        case unguarded
    }

    let shell: any GogglesShell
    let clock: any SessionClock
    let files: ReceiverFiles
    let options: Options
    let log: @Sendable (String) -> Void
    /// A second place for what the user must not miss. Without one, everything goes to `log`.
    let warn: (@Sendable (String) -> Void)?
    /// From here on a Stop no longer interrupts. Called before the goggles are set back.
    let shield: @Sendable () -> Void
    private let locked = Locked(State())

    public init(shell: any GogglesShell, clock: any SessionClock, files: ReceiverFiles, options: Options = Options(),
                shield: @escaping @Sendable () -> Void, log: @escaping @Sendable (String) -> Void,
                warn: (@Sendable (String) -> Void)? = nil) {
        self.shell = shell
        self.clock = clock
        self.files = files
        self.options = options
        self.shield = shield
        self.log = log
        self.warn = warn
    }

    var state: State {
        get { locked.value }
        set { locked.value = newValue }
    }

    func update(_ change: (inout State) -> Void) { locked.with(change) }

    func begin(_ step: Step) {
        update { if !$0.begun.contains(step) { $0.begun.append(step) } }
    }

    public var presence: Presence {
        let s = state
        if s.owesEnforcing, s.awaitsWatchdog, !s.receiverStarted { return .unguarded }
        return s.receiverStarted || s.owesEnforcing ? .guarded : .nothing
    }

    /// Whether `stop` has anything to do.
    public var needsStop: Bool {
        let s = state
        return s.receiverStarted || s.owesEnforcing || s.cannotRestore
    }

    // MARK: - Telling the user

    /// Logs a line and repeats it where the user looks.
    func tell(_ text: String) {
        log("      " + text)
        warn?(text)
    }

    /// Something could not be put right from here: says what, then what to do.
    func tellRecovery(_ text: String) {
        if let warn {
            log(text)
            warn(text + " " + Texts.recovery)
        } else {
            log(text + " " + Texts.recovery)
        }
    }
}
