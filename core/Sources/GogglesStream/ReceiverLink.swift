// Part of Shramko Goggles Link (AGPL-3.0-or-later).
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

/// TCP over `adb forward`.
public final class TCPLink: ReceiverLink {
    /// The goggles took nothing for this long: they hang, or the cable is out and adb has not noticed.
    private static let stuckAfter = 10.0

    private let connection: Connection
    private let signal: StopSignal

    public init(host: String = "127.0.0.1", port: UInt16 = Eyepiece.port, signal: StopSignal) throws(LinkLost) {
        self.signal = signal
        connection = try Connection(host: host, port: port)
    }

    public func send(_ bytes: [UInt8]) throws {
        var sent = 0, movedAt = signal.now
        while sent < bytes.count {
            try signal.check()
            switch bytes[sent...].withUnsafeBytes(connection.write) {
            case .moved(let count):
                sent += count
                movedAt = signal.now
            case .nothing:
                if signal.now - movedAt > Self.stuckAfter {
                    throw LinkLost("the goggles took no data for \(Int(Self.stuckAfter)) s")
                }
            case .failed(let why):
                throw LinkLost(why)
            }
        }
    }

    public func receive() throws(LinkLost) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        switch buffer.withUnsafeMutableBytes(connection.read) {
        case .moved(0): throw LinkLost("connection closed")
        case .moved(let count): return Array(buffer.prefix(count))
        case .nothing: return []
        case .failed(let why): throw LinkLost(why)
        }
    }

    /// Ends both directions; the socket itself goes when nobody uses this object any more.
    public func close() { connection.end() }
}

/// Sends the head pose to opentrack's "UDP over network" input: x, y, z, yaw, pitch, roll as doubles.
public final class OpentrackSender: Sendable {
    private let connection: Connection
    private let port: UInt16

    public init?(port: UInt16) {
        guard port != 0, let connection = Connection() else { return nil }
        (self.connection, self.port) = (connection, port)
    }

    static func packet(_ pose: Eyepiece.Pose) -> [UInt8] {
        [0, 0, 0, Double(pose.yaw), Double(pose.pitch), Double(pose.roll)].flatMap { value in
            (0..<8).map { UInt8(truncatingIfNeeded: value.bitPattern >> (8 * UInt64($0))) }
        }
    }

    public func send(_ pose: Eyepiece.Pose) { connection.send(Self.packet(pose), toLocal: port) }
}
