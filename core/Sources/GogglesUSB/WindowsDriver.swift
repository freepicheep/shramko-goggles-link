// Windows' own WinUSB driver for the goggles, and the way back. Changing a driver needs administrator rights, so the program starts
// itself once more for this step and Windows asks the user.
// Ported from setup_winusb and restore_usb in shramko_goggles_link.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).

/// The command line of the copy with administrator rights. It does this one step, says nothing, and ends with Windows' error code.
public enum DriverStep: Equatable, Sendable {
    /// The id is the one Windows has for the interface.
    case install(node: String, DriverUse)
    case restore

    private static let word = "driver-step"

    public init?(_ arguments: [String]) {
        guard arguments.first == Self.word else { return nil }
        if arguments.count == 4, arguments[1] == "install", let use = DriverUse(rawValue: arguments[2]) {
            self = .install(node: arguments[3], use)
        } else if arguments.dropFirst() == ["restore"] {
            self = .restore
        } else {
            return nil
        }
    }

    /// In one text, as Windows passes them. Ids have neither quotes nor spaces, nor a backslash at the end.
    var commandLine: String {
        switch self {
        case .install(let node, let use): "\(Self.word) install \(use.rawValue) \"\(node)\""
        case .restore: "\(Self.word) restore"
        }
    }
}

/// How the step with administrator rights went.
enum ElevatedStep: Equatable {
    case ended(UInt32), declined, noAnswer, unfinished, notStarted(UInt32)

    /// - Parameters:
    ///   - code: what `sgl_run_as_administrator` gave.
    ///   - seconds: how long that took. Windows closes a question nobody answers after about two minutes, and calls it a No.
    init(code: UInt32, exitCode: UInt32, seconds: Double) {
        self = switch code {
        case 0: .ended(exitCode)
        case 1223: seconds >= 100 ? .noAnswer : .declined
        case 1460: .noAnswer
        case 258, .max: .unfinished
        default: .notStarted(code)
        }
    }

    static let notice = "Windows will now ask \"Do you want to allow this app to make changes to your device?\" - click Yes. "
        + "The program waits about 2 minutes for your answer. If you see no question, look in the taskbar."

    enum Outcome: Equatable { case done, doneAfterReplugging, failed(String) }

    func outcome(or what: String) -> Outcome {
        switch self {
        case .ended(0): .done
        case .ended(3010): .doneAfterReplugging
        case .ended(let code): .failed("Windows did not do it (error \(code)), so \(what).")
        case .declined: .failed("You chose No when Windows asked, so \(what). Start again and click Yes.")
        case .noAnswer: .failed("Nobody answered Windows' question, so \(what). Start again and click Yes.")
        case .unfinished: .failed("The step with administrator rights did not finish in time, so \(what).")
        case .notStarted(let code): .failed("Windows could not start the step with administrator rights (error \(code)), so \(what).")
        }
    }
}

#if os(Windows)
import CWindowsUSB

extension WindowsUSB {
    private static let notFound: UInt32 = 1168, accessDenied: UInt32 = 5

    public func installDriver(on device: USBDeviceDescription, for use: DriverUse, notice: (String) -> Void) throws(USBError) -> Bool {
        let nodes = Self.nodes()
        guard let node = Self.find(device, in: nodes)?.interfaceToSetUp(for: use, canBeOpened: { Self.path(of: $0) != nil })
        else { return false }
        notice("The goggles need a one-time USB setup in Windows (no DJI software required). " + ElevatedStep.notice)
        switch run(.install(node: node.id, use)).outcome(or: "the driver was not set up") {
        case .done: return true
        case .doneAfterReplugging:
            notice("The driver is set up. Pull the USB-C cable out, wait 5 seconds and plug it in again.")
            return true
        case .failed(let why): throw .noDriver(why)
        }
    }

    public func restoreDriver(log: (String) -> Void) throws(USBError) {
        let before = WindowsDevice.all(in: Self.nodes()).flatMap(\.interfacesToRestore)
        guard !before.isEmpty else { return log("No goggles with the WinUSB driver are connected. Nothing was changed.") }
        log(ElevatedStep.notice)
        let outcome = run(.restore).outcome(or: "nothing was changed")
        if case .failed(let why) = outcome { throw .noDriver(why) }
        let after = WindowsDevice.all(in: Self.nodes()).flatMap(\.interfaces)
        for node in before {
            let now = after.first { $0.id.uppercased() == node.id.uppercased() }?.service
            log("Interface \(node.interface!): " + (now.map { $0.isEmpty ? "no driver" : "driver \($0)" } ?? "not listed now"))
        }
        log("Done. DJI Assistant 2 can use the goggles again.")
    }

    private func run(_ step: DriverStep) -> ElevatedStep {
        if sgl_is_administrator() { return .ended(Self.perform(step)) }
        let start = ContinuousClock.now
        var exitCode: UInt32 = 0
        let code = sgl_run_as_administrator(Self.wide(program), Self.wide(step.commandLine), 120_000, &exitCode)
        let time = ContinuousClock.now - start
        return ElevatedStep(code: code, exitCode: exitCode, seconds: Double(time.components.seconds))
    }

    /// The step itself. It looks at the device again: what it was started with may be old or wrong.
    public static func perform(_ step: DriverStep) -> UInt32 {
        guard (try? WindowsUSB().checkForAssistant()) != nil else { return accessDenied }
        let devices = WindowsDevice.all(in: nodes())
        switch step {
        case .install(let id, let use):
            let node = devices.lazy.compactMap { $0.interfaceToSetUp(for: use, canBeOpened: { path(of: $0) != nil }) }
                .first { $0.id.uppercased() == id.uppercased() }
            return node.map { sgl_install_winusb(wide($0.id), use == .adb) } ?? notFound
        case .restore:
            let errors = devices.flatMap(\.interfacesToRestore).map { sgl_remove_node(wide($0.id)) }.filter { $0 != 0 }
            sgl_wait(1500)
            let scan = sgl_look_for_devices()
            sgl_wait(4000)
            return errors.first ?? scan
        }
    }
}
#endif
