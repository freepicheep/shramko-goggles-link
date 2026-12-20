// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import GogglesProtocol
import GogglesStream

/// Where a run is. The raw values are the words of the Mac app's event protocol (mac-app/backend/gl_events.py).
public enum SessionState: String, Sendable, CaseIterable {
    case starting
    case waitingForUSB = "waiting_usb"
    case usbBusy = "usb_busy"
    case gogglesSilent = "goggles_silent"
    case enablingService = "enabling_service"
    case waitingForADB = "waiting_adb"
    case deploying
    case startingStream = "starting_stream"
    case streaming, stopping, stopped, uninstalling, done
}

/// A problem that ends a run. `text` is for the user.
public struct SessionProblem: Error, Equatable, Sendable {
    public enum Code: String, Sendable, CaseIterable {
        case secondCopy = "second_copy"
        case adbMissing = "adb_missing"
        case notGoggles3 = "not_goggles3"
        case twoGoggles = "two_goggles"
        case serviceModeFailed = "service_mode_failed"
        case adbNeverOnline = "adb_never_online"
        case deploySafetyStop = "deploy_safety_stop"
        case deployFailed = "deploy_failed"
        case deployRefused = "deploy_refused"
        case encodeFailed = "encode_failed"
        case windowClosed = "window_closed"
        /// The chosen file is not a film that can be shown all around.
        case filmRefused = "film_refused"
        case pictureStopped = "picture_stopped"
        case gogglesLost = "goggles_lost"
        case tinkerglass
        case usbBusy = "usb_busy"
        /// Windows has no driver for the goggles' USB link yet.
        case noDriver = "no_driver"
        /// DJI Assistant 2 runs on this PC, perhaps in the middle of a firmware update.
        case assistantOpen = "assistant_open"
        case gogglesSilent = "goggles_silent"
        case badOptions = "bad_options"
        case uninstallFailed = "uninstall_failed"
        case `internal`
    }

    public let code: Code
    public let text: String
    public init(_ code: Code, _ text: String) { (self.code, self.text) = (code, text) }
}

public struct ConnectedDevice: Equatable, Sendable {
    public var isConnected = true
    public var isInServiceMode: Bool?
    public var model: String?
    public var firmware: String?
    public var deviceID: String?

    public init(isConnected: Bool = true, isInServiceMode: Bool? = nil, model: String? = nil, firmware: String? = nil,
                deviceID: String? = nil) {
        (self.isConnected, self.isInServiceMode) = (isConnected, isInServiceMode)
        (self.model, self.firmware, self.deviceID) = (model, firmware, deviceID)
    }
}

public enum SessionEvent: Equatable, Sendable {
    case state(SessionState)
    case log(String)
    /// What the user must not miss.
    case warning(String)
    case device(ConnectedDevice)
    case numbers(StreamNumbers)
    case picture(capture: String, encoder: String, fps: Int, shown: Int)
}
