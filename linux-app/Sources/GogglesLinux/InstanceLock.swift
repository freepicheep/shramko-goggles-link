// Single-copy instance lock using POSIX flock(2) so two copies never talk to the same goggles at once.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public final class LinuxInstanceLock: @unchecked Sendable {
    private let fd: Int32
    public let lockPath: URL

    public init?(path: URL = LinuxInstanceLock.defaultPath()) {
        do {
            try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            return nil
        }
        let handle = open(path.path, O_CREAT | O_RDWR, 0o600)
        guard handle >= 0 else { return nil }
        if flock(handle, LOCK_EX | LOCK_NB) != 0 {
            close(handle)
            return nil
        }
        self.fd = handle
        self.lockPath = path
    }

    deinit {
        release()
    }

    public func release() {
        _ = flock(fd, LOCK_UN)
        _ = close(fd)
    }

    public static func defaultPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let base: URL
        if let xdg = environment["XDG_CACHE_HOME"], !xdg.isEmpty {
            base = URL(fileURLWithPath: xdg)
        } else {
            base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache")
        }
        return base.appendingPathComponent("shramko-goggles-link", isDirectory: true)
            .appendingPathComponent("running.lock")
    }
}
