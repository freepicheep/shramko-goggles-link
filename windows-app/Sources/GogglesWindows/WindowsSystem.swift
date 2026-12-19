// What only Windows has: the console, the lock against a second copy, staying awake.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#if os(Windows)
import Foundation
import GogglesProtocol
import WinSDK

/// Ctrl+C is read as a key. As a signal it would also end the adb command that is running, perhaps the one that gives the
/// goggles their protection back.
enum Console {
    private struct Handlers {
        var stop: @Sendable () -> Void = {}
        var close: @Sendable () -> Void = {}
    }

    private static let handlers = Locked(Handlers())
    /// The mode of the window's input before this program changed it.
    private static let before = Locked<DWORD?>(nil)
    private static let ctrlC: UInt16 = 3

    static func prepare() {
        _ = SetConsoleOutputCP(65001)      // UTF-8
        // adb's server outlives this program. It must not keep the pipes to the window open.
        for name in [STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE] {
            if let handle = GetStdHandle(name) { _ = SetHandleInformation(handle, DWORD(HANDLE_FLAG_INHERIT), 0) }
        }
    }

    /// - Parameter stop: for Ctrl+C; nil when another program says when to stop.
    static func listen(stop: (@Sendable () -> Void)?, close: @escaping @Sendable () -> Void) {
        handlers.value = Handlers(stop: stop ?? {}, close: close)
        _ = SetConsoleCtrlHandler({ event in
            let handlers = Console.handlers.value
            switch event {
            case 0, 1: handlers.stop()      // Ctrl+C, Ctrl+Break
            default: handlers.close()       // window closed, log-off, shutdown: Windows ends the program after this
            }
            return true
        }, true)

        var mode: DWORD = 0
        guard stop != nil, let input = GetStdHandle(STD_INPUT_HANDLE), GetConsoleMode(input, &mode) else { return }
        before.value = mode
        // No signal for Ctrl+C, no waiting for Enter, no echo.
        _ = SetConsoleMode(input, mode & ~0x0007)
        Thread.detachNewThread {
            var key: UInt16 = 0, count: DWORD = 0
            guard let input = GetStdHandle(STD_INPUT_HANDLE) else { return }
            while ReadConsoleW(input, &key, 1, &count, nil), count == 1 {
                if key == ctrlC { handlers.value.stop() }
            }
        }
    }

    static func restore() {
        if let mode = before.value, let input = GetStdHandle(STD_INPUT_HANDLE) { _ = SetConsoleMode(input, mode) }
    }
}

/// One copy per PC, whichever program: the mutex of orchestrator/instance_guard.py. Windows frees it when the process ends.
final class InstanceLock {
    /// SYSTEM and Administrators everything, every user enough to see that it is taken.
    private static let rights = "D:(A;;GA;;;SY)(A;;GA;;;BA)(A;;0x00100000;;;AU)"
    private static let synchronize: DWORD = 0x0010_0000

    private let handle: HANDLE

    /// nil when another copy holds it, or when that cannot be told.
    init?() {
        var descriptor: PSECURITY_DESCRIPTOR?
        _ = Self.rights.withCString(encodedAs: UTF16.self) {
            ConvertStringSecurityDescriptorToSecurityDescriptorW($0, 1, &descriptor, nil)
        }
        defer { if let descriptor { LocalFree(descriptor) } }
        var attributes = SECURITY_ATTRIBUTES(nLength: DWORD(MemoryLayout<SECURITY_ATTRIBUTES>.size),
                                             lpSecurityDescriptor: descriptor, bInheritHandle: false)
        let made = #"Global\ShramkoGogglesLink-1"#.withCString(encodedAs: UTF16.self) {
            CreateMutexExW(&attributes, $0, 0, Self.synchronize)
        }
        guard let made else { return nil }
        let state = WaitForSingleObject(made, 0)
        // 0x80: the last copy was killed while it held the mutex, which is ours now.
        guard state == 0 || state == 0x80 else {
            _ = CloseHandle(made)
            return nil
        }
        handle = made
    }

    deinit { _ = CloseHandle(handle) }
}

/// Neither the display nor the PC goes to sleep while the goggles show it. Holds for the thread that calls it.
enum KeepAwake {
    private static let continuous: UInt32 = 0x8000_0000, system: UInt32 = 1, display: UInt32 = 2

    static func begin() { _ = SetThreadExecutionState(continuous | system | display) }
    static func end() { _ = SetThreadExecutionState(continuous) }
}
#endif
