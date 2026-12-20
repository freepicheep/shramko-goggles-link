// Cross-platform TCP listener and accepted connection for local-network phone streaming and loopback relays.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif os(Windows)
import WinSDK
#endif

#if os(Windows)
typealias PhoneSocketHandle = SOCKET
private let invalidPhoneSocket: PhoneSocketHandle = INVALID_SOCKET
#else
typealias PhoneSocketHandle = Int32
private let invalidPhoneSocket: PhoneSocketHandle = -1
#endif

public enum PhoneSocketError: Error, Equatable, Sendable, CustomStringConvertible {
    case failed(String)
    case timedOut
    case closed

    public var description: String {
        switch self {
        case .failed(let m): m
        case .timedOut: "timed out"
        case .closed: "connection closed"
        }
    }
}

private enum PhoneSockets {
    #if os(Windows)
    private static let started: Bool = {
        var data = WSADATA()
        return WSAStartup(0x0202, &data) == 0
    }()
    #endif

    static func ensureInit() throws(PhoneSocketError) {
        #if os(Windows)
        guard started else { throw .failed("WSAStartup failed") }
        #endif
    }

    static func openTCP() throws(PhoneSocketError) -> PhoneSocketHandle {
        try ensureInit()
        #if os(Windows)
        let fd = socket(AF_INET, SOCK_STREAM, Int32(IPPROTO_TCP.rawValue))
        #elseif canImport(Darwin)
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #else
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard fd != invalidPhoneSocket else { throw .failed("socket() failed") }
        return fd
    }

    static func closeHandle(_ fd: PhoneSocketHandle) {
        guard fd != invalidPhoneSocket else { return }
        #if os(Windows)
        _ = closesocket(fd)
        #else
        _ = close(fd)
        #endif
    }

    static func shutdownWrite(_ fd: PhoneSocketHandle) {
        guard fd != invalidPhoneSocket else { return }
        #if os(Windows)
        _ = shutdown(fd, SD_SEND)
        #else
        _ = shutdown(fd, Int32(SHUT_WR))
        #endif
    }

    static func shutdownBoth(_ fd: PhoneSocketHandle) {
        guard fd != invalidPhoneSocket else { return }
        #if os(Windows)
        _ = shutdown(fd, SD_BOTH)
        #else
        _ = shutdown(fd, Int32(SHUT_RDWR))
        #endif
    }

    static func setReuseAddr(_ fd: PhoneSocketHandle) {
        var one: Int32 = 1
        withUnsafePointer(to: &one) { ptr in
            #if os(Windows)
            _ = ptr.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<Int32>.size) {
                setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, $0, Int32(MemoryLayout<Int32>.size))
            }
            #else
            _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, ptr, socklen_t(MemoryLayout<Int32>.size))
            #endif
        }
    }

    static func setNoDelay(_ fd: PhoneSocketHandle) {
        var one: Int32 = 1
        withUnsafePointer(to: &one) { ptr in
            #if os(Windows)
            _ = ptr.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<Int32>.size) {
                setsockopt(fd, Int32(IPPROTO_TCP.rawValue), TCP_NODELAY, $0, Int32(MemoryLayout<Int32>.size))
            }
            #else
            _ = setsockopt(fd, Int32(IPPROTO_TCP), TCP_NODELAY, ptr, socklen_t(MemoryLayout<Int32>.size))
            #endif
        }
    }

    /// Waits up to `timeoutSeconds` for `fd` to become readable. Returns true if readable, false on timeout.
    static func pollReadable(_ fd: PhoneSocketHandle, timeoutSeconds: Double) throws(PhoneSocketError) -> Bool {
        let ms = max(0, Int32(min(timeoutSeconds * 1000.0, Double(Int32.max / 2))))
        #if os(Windows)
        var pfd = WSAPOLLFD(fd: fd, events: Int16(POLLRDNORM), revents: 0)
        let rc = WSAPoll(&pfd, 1, ms)
        if rc < 0 { throw .failed("WSAPoll failed") }
        return rc > 0
        #else
        var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let rc = poll(&pfd, 1, ms)
        if rc < 0 {
            if errno == EINTR { return false }
            throw .failed("poll failed (\(errno))")
        }
        return rc > 0
        #endif
    }
}

/// One connected TCP socket (used by `PhonePictureSource` and `ReverseRelay`).
public final class PhoneTCPConnection: @unchecked Sendable {
    private let lock = NSLock()
    private var fd: PhoneSocketHandle
    public let peerAddress: String

    init(fd: PhoneSocketHandle, peerAddress: String) {
        self.fd = fd
        self.peerAddress = peerAddress
        PhoneSockets.setNoDelay(fd)
    }

    deinit { close() }

    public static func connect(host: String, port: UInt16) throws(PhoneSocketError) -> PhoneTCPConnection {
        let fd = try PhoneSockets.openTCP()
        var addr = sockaddr_in()
        #if canImport(Darwin)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        #if os(Windows)
        addr.sin_family = ADDRESS_FAMILY(AF_INET)
        addr.sin_addr.S_un.S_addr = inet_addr(host)
        #else
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr(host)
        #endif
        addr.sin_port = port.bigEndian

        let rc: Int32 = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                #if os(Windows)
                WinSDK.connect(fd, $0, Int32(MemoryLayout<sockaddr_in>.size))
                #else
                DarwinOrGlibcConnect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                #endif
            }
        }
        guard rc == 0 else {
            PhoneSockets.closeHandle(fd)
            throw .failed("connect(\(host):\(port)) failed")
        }
        return PhoneTCPConnection(fd: fd, peerAddress: host)
    }

    public func read(maxBytes: Int, timeoutSeconds: Double) throws(PhoneSocketError) -> [UInt8] {
        let handle = lock.withLock { fd }
        guard handle != invalidPhoneSocket else { throw .closed }
        let ready = try PhoneSockets.pollReadable(handle, timeoutSeconds: timeoutSeconds)
        guard ready else { throw .timedOut }
        var buf = [UInt8](repeating: 0, count: maxBytes)
        let n: Int = buf.withUnsafeMutableBytes { raw in
            #if os(Windows)
            Int(recv(handle, raw.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(maxBytes), 0))
            #else
            recv(handle, raw.baseAddress!, maxBytes, 0)
            #endif
        }
        if n < 0 { throw .failed("recv failed") }
        if n == 0 { return [] }
        return Array(buf[0..<n])
    }

    public func writeAll(_ bytes: [UInt8]) throws(PhoneSocketError) {
        let handle = lock.withLock { fd }
        guard handle != invalidPhoneSocket else { throw .closed }
        var sent = 0
        while sent < bytes.count {
            let chunk = bytes.withUnsafeBytes { raw -> Int in
                let ptr = raw.baseAddress!.advanced(by: sent)
                let rem = bytes.count - sent
                #if os(Windows)
                return Int(send(handle, ptr.assumingMemoryBound(to: CChar.self), Int32(rem), 0))
                #else
                return send(handle, ptr, rem, 0)
                #endif
            }
            if chunk <= 0 { throw .failed("send failed") }
            sent += chunk
        }
    }

    public func shutdownWrite() {
        let handle = lock.withLock { fd }
        PhoneSockets.shutdownWrite(handle)
    }

    public func close() {
        let handle: PhoneSocketHandle = lock.withLock {
            let old = fd
            fd = invalidPhoneSocket
            return old
        }
        if handle != invalidPhoneSocket {
            PhoneSockets.shutdownBoth(handle)
            PhoneSockets.closeHandle(handle)
        }
    }
}

/// Bound TCP listening socket (strictly IPv4, `SO_REUSEADDR`).
public final class PhoneTCPListener: @unchecked Sendable {
    private let lock = NSLock()
    private var fd: PhoneSocketHandle
    public let boundAddress: String
    public let boundPort: UInt16

    public init(address: String, port: UInt16, backlog: Int32 = 4) throws(PhoneSocketError) {
        let fd = try PhoneSockets.openTCP()
        PhoneSockets.setReuseAddr(fd)

        var addr = sockaddr_in()
        #if canImport(Darwin)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        #if os(Windows)
        addr.sin_family = ADDRESS_FAMILY(AF_INET)
        addr.sin_addr.S_un.S_addr = inet_addr(address)
        #else
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr(address)
        #endif
        addr.sin_port = port.bigEndian

        let bindRC: Int32 = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                #if os(Windows)
                WinSDK.bind(fd, $0, Int32(MemoryLayout<sockaddr_in>.size))
                #else
                DarwinOrGlibcBind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                #endif
            }
        }
        guard bindRC == 0 else {
            PhoneSockets.closeHandle(fd)
            throw .failed("bind(\(address):\(port)) failed")
        }
        guard listen(fd, backlog) == 0 else {
            PhoneSockets.closeHandle(fd)
            throw .failed("listen(\(address):\(port)) failed")
        }

        // Read actual bound port (supports port 0 ephemeral ports in tests).
        var actual = sockaddr_in()
        #if os(Windows)
        var actualLen = Int32(MemoryLayout<sockaddr_in>.size)
        #else
        var actualLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        #endif
        let gotPort: UInt16 = withUnsafeMutablePointer(to: &actual) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = getsockname(fd, $0, &actualLen)
            }
            return UInt16(bigEndian: ptr.pointee.sin_port)
        }
        self.fd = fd
        self.boundAddress = address
        self.boundPort = gotPort
    }

    deinit { close() }

    public func accept(timeoutSeconds: Double) throws(PhoneSocketError) -> PhoneTCPConnection {
        let handle = lock.withLock { fd }
        guard handle != invalidPhoneSocket else { throw .closed }
        let ready = try PhoneSockets.pollReadable(handle, timeoutSeconds: timeoutSeconds)
        guard ready else { throw .timedOut }

        var peer = sockaddr_in()
        #if os(Windows)
        var peerLen = Int32(MemoryLayout<sockaddr_in>.size)
        #else
        var peerLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        #endif
        let client: PhoneSocketHandle = withUnsafeMutablePointer(to: &peer) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                #if os(Windows)
                WinSDK.accept(handle, $0, &peerLen)
                #else
                DarwinOrGlibcAccept(handle, $0, &peerLen)
                #endif
            }
        }
        guard client != invalidPhoneSocket else { throw .failed("accept() failed") }
        var ipBuf = [CChar](repeating: 0, count: 64)
        let peerIP: String = withUnsafePointer(to: &peer.sin_addr) { ptr in
            #if os(Windows)
            _ = inet_ntop(AF_INET, ptr, &ipBuf, ipBuf.count)
            #else
            _ = inet_ntop(AF_INET, ptr, &ipBuf, socklen_t(ipBuf.count))
            #endif
            let bytes = ipBuf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            return String(decoding: bytes, as: UTF8.self)
        }
        return PhoneTCPConnection(fd: client, peerAddress: peerIP)
    }

    public func close() {
        let handle: PhoneSocketHandle = lock.withLock {
            let old = fd
            fd = invalidPhoneSocket
            return old
        }
        if handle != invalidPhoneSocket {
            PhoneSockets.closeHandle(handle)
        }
    }
}

#if !os(Windows)
private func DarwinOrGlibcBind(_ fd: Int32, _ addr: UnsafePointer<sockaddr>, _ len: socklen_t) -> Int32 {
    #if canImport(Darwin)
    Darwin.bind(fd, addr, len)
    #else
    Glibc.bind(fd, addr, len)
    #endif
}

private func DarwinOrGlibcAccept(_ fd: Int32, _ addr: UnsafeMutablePointer<sockaddr>, _ len: UnsafeMutablePointer<socklen_t>) -> Int32 {
    #if canImport(Darwin)
    Darwin.accept(fd, addr, len)
    #else
    Glibc.accept(fd, addr, len)
    #endif
}

private func DarwinOrGlibcConnect(_ fd: Int32, _ addr: UnsafePointer<sockaddr>, _ len: socklen_t) -> Int32 {
    #if canImport(Darwin)
    Darwin.connect(fd, addr, len)
    #else
    Glibc.connect(fd, addr, len)
    #endif
}
#endif
