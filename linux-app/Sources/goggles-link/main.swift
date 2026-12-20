// Entry point for the Linux `goggles-link` binary.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesLinux
import GogglesUSB

#if os(Linux)
let code = LinuxProgram.run(Array(CommandLine.arguments.dropFirst()), bus: LinuxUSB())
exit(code)
#else
fputs("linux-app/goggles-link runs natively on Linux (libusb-1.0). On macOS use mac-app; on Windows use windows-app.\n", stderr)
exit(1)
#endif
