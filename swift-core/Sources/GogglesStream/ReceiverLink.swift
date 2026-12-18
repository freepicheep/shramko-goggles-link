// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import GogglesProtocol

/// The connection to the goggles ended. `cause` is what the connection itself said.
public struct LinkLost: Error, Equatable, Sendable {
    public let cause: String
    public init(_ cause: String) { self.cause = cause }
}

/// The connection to the receiver in the goggles. One thread sends, one receives.
public protocol ReceiverLink: Sendable {
    /// Sends all of it. Throws `LinkLost`, or `Interrupted` on a Stop.
    func send(_ bytes: [UInt8]) throws
    /// What has arrived, after at most half a second; empty when nothing did.
    func receive() throws(LinkLost) -> [UInt8]
    func close()
}

#if !os(Windows)
/// TCP over `adb forward`.
public final class TCPLink: ReceiverLink, @unchecked Sendable {
    /// The goggles took nothing for this long: they hang, or the cable is out and adb has not noticed.
    private static let stuckAfter = 10.0

    private let socket: Int32
    private let signal: StopSignal
    private let isClosed = Locked(false)

    public init(host: String = "127.0.0.1", port: UInt16 = Eyepiece.port, signal: StopSignal) throws(LinkLost) {
        #if canImport(Darwin)
        let stream = SOCK_STREAM
        #else
        let stream = Int32(SOCK_STREAM.rawValue)
        #endif
        self.signal = signal
        socket = Self.makeSocket(stream)
        guard socket >= 0 else { throw Self.failure("socket") }
        var one: Int32 = 1
        var half = timeval(tv_sec: 0, tv_usec: 500_000)
        let size = socklen_t(MemoryLayout<Int32>.size), timeSize = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(socket, Int32(IPPROTO_TCP), TCP_NODELAY, &one, size)
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &half, timeSize)
        setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &half, timeSize)
        #if canImport(Darwin)
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &one, size)
        #endif
        let result = withAddress(host, port) { connect(socket, $0, $1) }
        guard result == 0 else {
            let failure = Self.failure("cannot reach the receiver in the goggles")
            _ = Self.closeSocket(socket)
            throw failure
        }
    }

    deinit { _ = Self.closeSocket(socket) }

    public func send(_ bytes: [UInt8]) throws {
        var sent = 0, movedAt = signal.now
        while sent < bytes.count {
            try signal.check()
            let count = bytes[sent...].withUnsafeBytes { write(socket, $0.baseAddress, $0.count) }
            if count > 0 {
                sent += count
                movedAt = signal.now
            } else if count < 0, [EAGAIN, EWOULDBLOCK, EINTR].contains(errno) {
                if signal.now - movedAt > Self.stuckAfter {
                    throw LinkLost("the goggles took no data for \(Int(Self.stuckAfter)) s")
                }
            } else {
                throw Self.failure(nil)
            }
        }
    }

    public func receive() throws(LinkLost) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        let count = buffer.withUnsafeMutableBytes { read(socket, $0.baseAddress, $0.count) }
        if count > 0 { return Array(buffer.prefix(count)) }
        if count < 0, [EAGAIN, EWOULDBLOCK, EINTR].contains(errno) { return [] }
        throw count == 0 ? LinkLost("connection closed") : Self.failure(nil)
    }

    /// Ends both directions; the socket itself goes when nobody uses this object any more.
    public func close() {
        if !isClosed.with({ was in defer { was = true }; return was }) { shutdown(socket, Int32(SHUT_RDWR)) }
    }

    private static func failure(_ what: String?) -> LinkLost {
        let why = String(cString: strerror(errno))
        return LinkLost(what.map { "\($0) (\(why))" } ?? why)
    }
}

extension TCPLink {
    // The members above hide the C functions of the same names.
    fileprivate static func makeSocket(_ type: Int32) -> Int32 { platformSocket(AF_INET, type, 0) }
    fileprivate static func closeSocket(_ socket: Int32) -> Int32 { platformClose(socket) }
}

private func platformSocket(_ family: Int32, _ type: Int32, _ proto: Int32) -> Int32 { socket(family, type, proto) }
private func platformClose(_ descriptor: Int32) -> Int32 { close(descriptor) }

private func withAddress<R>(_ host: String, _ port: UInt16, _ body: (UnsafePointer<sockaddr>, socklen_t) -> R) -> R {
    var address = sockaddr_in()
    #if canImport(Darwin)
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    #endif
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = port.bigEndian
    address.sin_addr.s_addr = inet_addr(host)
    return withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
    }
}

/// Sends the head pose to opentrack's "UDP over network" input: x, y, z, yaw, pitch, roll as doubles.
public final class OpentrackSender: Sendable {
    private let socket: Int32
    private let port: UInt16

    public init?(port: UInt16) {
        #if canImport(Darwin)
        let datagram = SOCK_DGRAM
        #else
        let datagram = Int32(SOCK_DGRAM.rawValue)
        #endif
        socket = platformSocket(AF_INET, datagram, 0)
        self.port = port
        guard port != 0, socket >= 0 else { return nil }
    }

    deinit { _ = platformClose(socket) }

    static func packet(_ pose: Eyepiece.Pose) -> [UInt8] {
        [0, 0, 0, Double(pose.yaw), Double(pose.pitch), Double(pose.roll)].flatMap { value in
            (0..<8).map { UInt8(truncatingIfNeeded: value.bitPattern >> (8 * UInt64($0))) }
        }
    }

    public func send(_ pose: Eyepiece.Pose) {
        let packet = Self.packet(pose)
        _ = withAddress("127.0.0.1", port) { sendto(socket, packet, packet.count, 0, $0, $1) }
    }
}
#endif
