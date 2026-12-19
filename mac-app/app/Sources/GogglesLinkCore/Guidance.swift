import Foundation

/// What the app tells the user: status lines, and help for each problem the backend can report.
public enum Guidance {
    public struct Help: Equatable, Sendable {
        public let title: String
        public let advice: String
    }

    public static func status(for state: BackendState, kind: SessionKind) -> String {
        switch state {
        case .starting: return String(localized: "Starting…")
        case .waitingUSB: return String(localized: "Waiting for the goggles on the USB port…")
        case .usbBusy: return String(localized: "Another program is using the goggles")
        case .gogglesSilent: return String(localized: "The goggles are connected but not answering yet")
        case .enablingService: return String(localized: "Enabling the goggles' service mode…")
        case .waitingADB: return String(localized: "Waiting for the connection to the goggles…")
        case .deploying: return String(localized: "Setting up the receiver in the goggles…")
        case .startingStream: return String(localized: "Starting the picture…")
        case .streaming: return String(localized: "Picture is live in the goggles")
        case .reconnecting: return String(localized: "Connection lost – waiting for the goggles…")
        case .stopping: return String(localized: "Stopping – the goggles are returning to the DJI view…")
        case .stopped: return String(localized: "Stopped")
        case .uninstalling: return String(localized: "Removing the receiver from the goggles…")
        case .done: return kind == .uninstall ? String(localized: "Receiver removed") : String(localized: "Done")
        }
    }

    /// Extra hint under the status line, for the states where the user can do something.
    public static func hint(for state: BackendState) -> String? {
        switch state {
        case .waitingUSB:
            return String(localized: """
                Plug in the cable first, then switch the goggles on. If they were already on: \
                switch them off and back on with the cable plugged in. If the Mac loses them as soon as \
                they are on, use a USB-A to USB-C data cable with an adapter: through USB-C on both ends \
                the goggles can take the Mac for a phone.
                """)
        case .usbBusy:
            return String(localized: """
                DJI Assistant 2 or another program is holding the goggles. Please quit it – \
                things will then continue on their own.
                """)
        case .gogglesSilent:
            return String(localized: """
                They may still be starting up. If this lasts, they are most likely switched off and only \
                charging: switch them on. If they are on, switch them off and on again.
                """)
        case .deploying:
            return String(localized: "Takes about 20 seconds. Do not press the goggles' buttons in the meantime.")
        case .reconnecting:
            return String(localized: """
                Keep the window open: the picture comes back on its own as soon as the goggles \
                are back.
                """)
        case .stopping:
            return String(localized: "Please wait 5–15 seconds and do not unplug the cable yet.")
        default:
            return nil
        }
    }

    public static func help(forErrorCode code: String) -> Help {
        switch code {
        case "second_copy":
            return Help(title: String(localized: "Shramko Goggles Link is already running"),
                        advice: String(localized: """
                            Only one window may talk to the goggles. Close the other instance.
                            """))
        case "adb_missing":
            return Help(title: String(localized: "adb is missing"),
                        advice: String(localized: "Open “System check” and install the Android Platform-Tools."))
        case "ffmpeg_missing":
            return Help(title: String(localized: "ffmpeg is missing"),
                        advice: String(localized: "Open “System check” and install ffmpeg."))
        case "libusb_missing":
            return Help(title: String(localized: "USB library is missing"),
                        advice: String(localized: "Open “System check” and install libusb."))
        case "not_goggles3":
            return Help(title: String(localized: "This is not a DJI Goggles 3"),
                        advice: String(localized: """
                            Only the DJI Goggles 3 is supported. Nothing was changed on the connected device.
                            """))
        case "two_goggles":
            return Help(title: String(localized: "Several goggles connected"),
                        advice: String(localized: "Please connect only one DJI Goggles 3."))
        case "service_mode_failed":
            return Help(title: String(localized: "Service mode not reached"),
                        advice: String(localized: """
                            Switch the goggles off and back on with the cable plugged in, then start again.
                            """))
        case "adb_never_online":
            return Help(title: String(localized: "No connection to the goggles"),
                        advice: String(localized: """
                            The goggles switched modes but do not respond. Plug the cable directly into \
                            the Mac, switch the goggles off and on, and start again.
                            """))
        case "deploy_safety_stop":
            return Help(title: String(localized: "Stopped for safety"),
                        advice: String(localized: """
                            A check on the goggles failed; it will not be retried. Switch the goggles off \
                            and on again now – that resets them.
                            """))
        case "deploy_failed":
            return Help(title: String(localized: "Setup in the goggles failed"),
                        advice: String(localized: """
                            Switch the goggles off and on, reconnect and start again. If it happens again, \
                            the log (with the firmware version) helps with troubleshooting. Known issue: \
                            on some goggles with firmware 01.00.1600 this step fails on the Mac.
                            """))
        case "deploy_refused":
            return Help(title: String(localized: "The goggles refused the receiver"),
                        advice: String(localized: """
                            Nothing was installed. Switch the goggles off and on before the next try; if it \
                            happens again, send us the log: it has the facts we need.
                            """))
        case "goggles_lost":
            return Help(title: String(localized: "The connection to the goggles ended"),
                        advice: String(localized: """
                            For the picture again: connect the goggles, switch them on and start again.
                            """))
        case "picture_stopped":
            return Help(title: String(localized: "The goggles stopped showing the picture"),
                        advice: String(localized: """
                            The goggles return to their own screen; if they do not, switch them off and on. \
                            Then start again.
                            """))
        case "tinkerglass":
            return Help(title: String(localized: "These goggles run tinkerglass"),
                        advice: String(localized: """
                            Its receiver and this one must not act on the same goggles. In tinkerglass' web \
                            app turn off “Start automatically at power-on”, then switch the goggles off and \
                            on again.
                            """))
        case "usb_busy":
            return Help(title: String(localized: "Another program is using the goggles"),
                        advice: String(localized: """
                            Quit DJI Assistant 2, or restart the Mac, and start again.
                            """))
        case "assistant_open":
            return Help(title: String(localized: "DJI Assistant 2 is open"),
                        advice: String(localized: """
                            If it is updating firmware, let that finish first. Then quit it and start again.
                            """))
        case "no_driver":
            return Help(title: String(localized: "The USB driver is missing"),
                        advice: String(localized: "The log says what to do."))
        case "goggles_silent":
            return Help(title: String(localized: "The goggles do not answer"),
                        advice: String(localized: """
                            Most likely they are switched off and only charging. Switch them on (or off and \
                            on again) and start again.
                            """))
        case "encode_failed":
            return Help(title: String(localized: "Could not encode the screen"),
                        advice: String(localized: """
                            Check under System Settings → Privacy & Security → Screen Recording whether \
                            Shramko Goggles Link is allowed, and start again.
                            """))
        case "window_closed":
            return Help(title: String(localized: "The window you chose was closed"),
                        advice: String(localized: "Choose another window, or the whole screen, and start again."))
        case "film_refused":
            return Help(title: String(localized: "This film cannot be shown all around"),
                        advice: String(localized: """
                            Choose an equirectangular 360° or 180° film (mp4, mov, m4v). Films straight from a 360° camera \
                            must be exported by the camera's own program first.
                            """))
        case "bad_options":
            return Help(title: String(localized: "Settings not accepted"),
                        advice: String(localized: """
                            Reset the stream settings to “Automatic” and start again.
                            """))
        case "uninstall_failed":
            return Help(title: String(localized: "Removal not completed"),
                        advice: String(localized: """
                            Switch the goggles off and on, then run “Remove receiver” again.
                            """))
        default:
            return Help(title: String(localized: "Unexpected problem"),
                        advice: String(localized: """
                            Details are in the log. If the goggles do not show their own screen, switch \
                            them off and on.
                            """))
        }
    }

    public static func name(of tool: Toolchain.Tool) -> String {
        switch tool {
        case .python: return "Python 3"
        case .backend: return String(localized: "Helper program (gl_backend)")
        case .upstream: return String(localized: "Shramko Goggles Link core")
        case .pyusb: return "pyusb"
        case .adb: return "adb (Android Platform-Tools)"
        case .ffmpeg: return "ffmpeg"
        case .libusb: return "libusb"
        }
    }

    /// The Homebrew command that installs a missing tool; nil for parts that ship inside the app.
    public static func installCommand(for tool: Toolchain.Tool) -> String? {
        switch tool {
        case .python: return "brew install python"
        case .adb: return "brew install --cask android-platform-tools"
        case .ffmpeg: return "brew install ffmpeg"
        case .libusb: return "brew install libusb"
        case .backend, .upstream, .pyusb: return nil
        }
    }
}
