// The system's sockets, the same few calls on every system. Part of Shramko Goggles Link (AGPL-3.0-or-later).
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif os(Windows)
import WinSDK
#endif

/// What one attempt to move bytes came to.
enum Transfer: Equatable {
    case moved(Int)
    /// Nothing within half a second.
    case nothing
    case failed(String)
}

#if os(Windows)
typealias SocketHandle = SOCKET
#else
typealias SocketHandle = Int32
#endif

/// One socket to this computer's own address. Closed with the object.
final class Connection: Sendable {
    private let socket: SocketHandle

    /// TCP. Throws why there is no connection.
    init(host: String, port: UInt16) throws(LinkLost) {
        guard let socket = System.open(isStream: true) else { throw LinkLost("socket (\(System.problem()))") }
        self.socket = socket
        guard withAddress(host, port, { connect(socket, $0, $1) }) == 0 else {
            throw LinkLost("cannot reach the receiver in the goggles (\(System.problem()))")
        }
        System.prepare(socket)
    }

    /// UDP.
    init?() {
        guard let socket = System.open(isStream: false) else { return nil }
        self.socket = socket
    }

    deinit { System.close(socket) }

    func write(_ bytes: UnsafeRawBufferPointer) -> Transfer { System.write(socket, bytes) }
    func read(into buffer: UnsafeMutableRawBufferPointer) -> Transfer { System.read(socket, buffer) }
    func send(_ packet: [UInt8], toLocal port: UInt16) { System.send(socket, packet, port) }
    /// Ends both directions, so that a read in another thread returns.
    func end() { System.end(socket) }
}

private func withAddress<R>(_ host: String, _ port: UInt16, _ body: (UnsafePointer<sockaddr>, socklen_t) -> R) -> R {
    var address = sockaddr_in()
    #if canImport(Darwin)
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    #endif
    #if os(Windows)
    address.sin_family = ADDRESS_FAMILY(AF_INET)
    address.sin_addr.S_un.S_addr = inet_addr(host)
    #else
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr(host)
    #endif
    address.sin_port = port.bigEndian
    return withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
}

private let halfASecond: Int32 = 500     // milliseconds

#if os(Windows)
private enum System {
    /// Windows wants this once before any socket.
    private static let isStarted: Bool = {
        var data = WSADATA()
        return WSAStartup(0x0202, &data) == 0
    }()

    static func open(isStream: Bool) -> SocketHandle? {
        guard isStarted else { return nil }
        let new = isStream ? socket(AF_INET, SOCK_STREAM, Int32(IPPROTO_TCP.rawValue))
            : socket(AF_INET, SOCK_DGRAM, Int32(IPPROTO_UDP.rawValue))
        return new == ~0 ? nil : new
    }

    /// No waiting in the calls themselves: after a time-out of its own a Windows socket must not be used again.
    static func prepare(_ socket: SocketHandle) {
        var one: Int32 = 1, isNonBlocking: UInt32 = 1
        withUnsafeBytes(of: &one) {
            _ = setsockopt(socket, Int32(IPPROTO_TCP.rawValue), TCP_NODELAY, $0.baseAddress?.assumingMemoryBound(to: CChar.self), 4)
        }
        let fionbio = Int32(bitPattern: 0x8004_667E)
        _ = ioctlsocket(socket, fionbio, &isNonBlocking)
    }

    private static func waits(_ socket: SocketHandle, for events: Int32) -> Bool {
        var one = WSAPOLLFD(fd: socket, events: SHORT(events), revents: 0)
        return WSAPoll(&one, 1, halfASecond) != 0       // an error shows in the call that follows
    }

    private static func result(_ count: Int32) -> Transfer {
        if count >= 0 { return .moved(Int(count)) }
        return WSAGetLastError() == WSAEWOULDBLOCK ? .nothing : .failed(problem())
    }

    static func write(_ socket: SocketHandle, _ bytes: UnsafeRawBufferPointer) -> Transfer {
        func once() -> Transfer {
            result(WinSDK.send(socket, bytes.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(clamping: bytes.count), 0))
        }
        let first = once()
        guard first == .nothing, waits(socket, for: 0x0010) else { return first }       // POLLWRNORM
        return once()
    }

    static func read(_ socket: SocketHandle, _ buffer: UnsafeMutableRawBufferPointer) -> Transfer {
        guard waits(socket, for: 0x0100) else { return .nothing }                       // POLLRDNORM
        return result(recv(socket, buffer.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(clamping: buffer.count), 0))
    }

    static func send(_ socket: SocketHandle, _ packet: [UInt8], _ port: UInt16) {
        packet.withUnsafeBytes { bytes in
            _ = withAddress("127.0.0.1", port) {
                sendto(socket, bytes.baseAddress?.assumingMemoryBound(to: CChar.self), Int32(bytes.count), 0, $0, $1)
            }
        }
    }

    static func end(_ socket: SocketHandle) { _ = shutdown(socket, 2) }       // SD_BOTH
    static func close(_ socket: SocketHandle) { _ = closesocket(socket) }
    static func problem() -> String { "Windows error \(WSAGetLastError())" }
}
#else
private enum System {
    static func open(isStream: Bool) -> SocketHandle? {
        #if canImport(Darwin)
        let type = isStream ? SOCK_STREAM : SOCK_DGRAM
        #else
        let type = Int32((isStream ? SOCK_STREAM : SOCK_DGRAM).rawValue)
        #endif
        let new = socket(AF_INET, type, 0)
        guard new >= 0 else { return nil }
        #if canImport(Darwin)
        var one: Int32 = 1
        setsockopt(new, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        return new
    }

    static func prepare(_ socket: SocketHandle) {
        var one: Int32 = 1
        var half = timeval(tv_sec: 0, tv_usec: .init(halfASecond * 1000))
        let timeSize = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(socket, Int32(IPPROTO_TCP), TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &half, timeSize)
        setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &half, timeSize)
    }

    private static func result(_ count: Int) -> Transfer {
        if count >= 0 { return .moved(count) }
        return [EAGAIN, EWOULDBLOCK, EINTR].contains(errno) ? .nothing : .failed(problem())
    }

    private static var flags: Int32 {
        #if canImport(Darwin)
        0
        #else
        Int32(MSG_NOSIGNAL.rawValue)
        #endif
    }

    static func write(_ socket: SocketHandle, _ bytes: UnsafeRawBufferPointer) -> Transfer {
        #if canImport(Darwin)
        result(Darwin.send(socket, bytes.baseAddress, bytes.count, flags))
        #else
        result(Glibc.send(socket, bytes.baseAddress, bytes.count, flags))
        #endif
    }

    static func read(_ socket: SocketHandle, _ buffer: UnsafeMutableRawBufferPointer) -> Transfer {
        result(recv(socket, buffer.baseAddress, buffer.count, 0))
    }

    static func send(_ socket: SocketHandle, _ packet: [UInt8], _ port: UInt16) {
        _ = withAddress("127.0.0.1", port) { sendto(socket, packet, packet.count, 0, $0, $1) }
    }

    static func end(_ socket: SocketHandle) { _ = shutdown(socket, Int32(SHUT_RDWR)) }

    static func close(_ socket: SocketHandle) {
        #if canImport(Darwin)
        _ = Darwin.close(socket)
        #else
        _ = Glibc.close(socket)
        #endif
    }

    static func problem() -> String { String(cString: strerror(errno)) }
}
#endif
