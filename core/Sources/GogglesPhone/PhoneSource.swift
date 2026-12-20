// PictureSource backed by a local-network phone H.264 Annex-B TCP stream.
// Pairs with constant-time code check and enforces H264Gate + StreamGate before delivering any frame.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol
import GogglesStream

public struct PhoneSourceOptions: Equatable, Sendable {
    public var bindAddress: String = "127.0.0.1"
    public var port: UInt16 = 42425
    public var pairingCode: String
    public var expectedFPS: Int = 30
    public var acceptTimeoutSeconds: Double = PhoneConstants.acceptTimeoutSeconds
    public var pairingTimeoutSeconds: Double = PhoneConstants.pairingTimeoutSeconds
    public var recvTimeoutSeconds: Double = PhoneConstants.recvTimeoutSeconds

    public init(
        bindAddress: String = "127.0.0.1",
        port: UInt16 = 42425,
        pairingCode: String,
        expectedFPS: Int = 30,
        acceptTimeoutSeconds: Double = PhoneConstants.acceptTimeoutSeconds,
        pairingTimeoutSeconds: Double = PhoneConstants.pairingTimeoutSeconds,
        recvTimeoutSeconds: Double = PhoneConstants.recvTimeoutSeconds
    ) {
        self.bindAddress = bindAddress
        self.port = port
        self.pairingCode = pairingCode
        self.expectedFPS = expectedFPS
        self.acceptTimeoutSeconds = acceptTimeoutSeconds
        self.pairingTimeoutSeconds = pairingTimeoutSeconds
        self.recvTimeoutSeconds = recvTimeoutSeconds
    }
}

public final class PhonePictureSource: PictureSource, @unchecked Sendable {
    public let capture = "phone"
    public let encoder = "phone-h264"

    private let options: PhoneSourceOptions
    private let log: @Sendable (String) -> Void
    private let lock = NSLock()
    private var listener: PhoneTCPListener?
    private var activeConnection: PhoneTCPConnection?
    private var worker: Thread?
    private var stopped = false
    private var boundPortValue: UInt16 = 0

    public init(options: PhoneSourceOptions, log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.options = options
        self.log = log
    }

    /// Actual port bound after `start(...)` succeeds (useful when `options.port == 0` in tests).
    public var boundPort: UInt16 { lock.withLock { boundPortValue } }

    public func start(fps: Int, megabits: Double, keyframeSeconds: Int, sink: PictureSink) throws {
        guard PhoneConstants.fpsRange.contains(options.expectedFPS) else {
            throw PhoneStreamError("--phone-fps must be between \(PhoneConstants.fpsRange.lowerBound) and \(PhoneConstants.fpsRange.upperBound)")
        }
        guard !options.pairingCode.isEmpty else {
            throw PhoneStreamError("a pairing code is required for phone streaming")
        }
        let validatedAddress = try PhoneNetwork.checkListenAddress(options.bindAddress)
        let srv = try PhoneTCPListener(address: validatedAddress, port: options.port)
        lock.withLock {
            stopped = false
            listener = srv
            boundPortValue = srv.boundPort
        }
        log("Listening for phone stream on \(validatedAddress):\(srv.boundPort)")

        let thread = Thread { [weak self] in
            self?.runLoop(listener: srv, sink: sink)
        }
        thread.name = "GogglesPhone.PhonePictureSource"
        lock.withLock { worker = thread }
        thread.start()
    }

    public func requestKeyPicture() {}

    public func stop() {
        let (srv, conn) = lock.withLock { () -> (PhoneTCPListener?, PhoneTCPConnection?) in
            stopped = true
            let s = listener; listener = nil
            let c = activeConnection; activeConnection = nil
            return (s, c)
        }
        conn?.close()
        srv?.close()
    }

    public func stillPicture(saying text: String) -> [UInt8]? { nil }

    private func isStopped() -> Bool { lock.withLock { stopped } }

    private func runLoop(listener srv: PhoneTCPListener, sink: PictureSink) {
        defer { srv.close() }
        let acceptDeadline = ProcessInfo.processInfo.systemUptime + options.acceptTimeoutSeconds
        var connection: PhoneTCPConnection?

        while !isStopped() {
            let left = acceptDeadline - ProcessInfo.processInfo.systemUptime
            if left <= 0 {
                sink.fail(SourceFailure("no phone connected within \(Int(options.acceptTimeoutSeconds)) s", isFinal: true))
                return
            }
            do {
                connection = try srv.accept(timeoutSeconds: min(0.25, left))
                break
            } catch PhoneSocketError.timedOut {
                continue
            } catch {
                if !isStopped() {
                    sink.fail(SourceFailure("phone listener failed: \(error)", isFinal: true))
                }
                return
            }
        }

        guard let conn = connection else { return }
        lock.withLock { activeConnection = conn }
        defer {
            conn.close()
            lock.withLock { if activeConnection === conn { activeConnection = nil } }
        }
        log("Phone connected from \(PhoneNetwork.maskIP(conn.peerAddress))")

        var receiver = PhoneReceiver(pairingCode: options.pairingCode, expectedFPS: options.expectedFPS)
        do {
            let leftover = try readPairing(conn: conn, receiver: &receiver)
            if !leftover.isEmpty {
                for au in try receiver.feed(leftover) {
                    sink.deliver(au, isKey: AnnexB.isIDR(au))
                }
            }
            var lastReceived = ProcessInfo.processInfo.systemUptime
            while !isStopped() {
                let chunk: [UInt8]
                do {
                    chunk = try conn.read(maxBytes: 65536, timeoutSeconds: 0.25)
                } catch PhoneSocketError.timedOut {
                    if ProcessInfo.processInfo.systemUptime - lastReceived >= options.recvTimeoutSeconds {
                        throw PhoneStreamError("the phone sent nothing for \(options.recvTimeoutSeconds) s")
                    }
                    continue
                }
                if chunk.isEmpty { break }
                lastReceived = ProcessInfo.processInfo.systemUptime
                for au in try receiver.feed(chunk) {
                    sink.deliver(au, isKey: AnnexB.isIDR(au))
                }
            }
            for au in try receiver.flush() {
                sink.deliver(au, isKey: AnnexB.isIDR(au))
            }
            if !isStopped() {
                sink.fail(SourceFailure("phone disconnected", isFinal: true))
            }
        } catch let err as PhoneStreamError {
            if !isStopped() {
                sink.fail(SourceFailure(err.message, isFinal: true))
            }
        } catch {
            if !isStopped() {
                sink.fail(SourceFailure("phone stream error: \(error)", isFinal: true))
            }
        }
    }

    private func readPairing(conn: PhoneTCPConnection, receiver: inout PhoneReceiver) throws -> [UInt8] {
        let deadline = ProcessInfo.processInfo.systemUptime + options.pairingTimeoutSeconds
        var line: [UInt8] = []
        while !isStopped() {
            let left = deadline - ProcessInfo.processInfo.systemUptime
            if left <= 0 {
                throw PhoneStreamError("no pairing code within \(options.pairingTimeoutSeconds) s")
            }
            let data: [UInt8]
            do {
                data = try conn.read(maxBytes: 256, timeoutSeconds: min(0.25, left))
            } catch PhoneSocketError.timedOut {
                continue
            }
            if data.isEmpty {
                throw PhoneStreamError("connection closed before the pairing code")
            }
            if let nl = data.firstIndex(of: 0x0A) {
                if line.count + nl > PhoneConstants.pairingMaxBytes {
                    throw PhoneStreamError("the pairing line is longer than \(PhoneConstants.pairingMaxBytes) bytes; connection closed")
                }
                line.append(contentsOf: data[..<nl])
                try receiver.pair(line: line)
                return Array(data[(nl + 1)...])
            } else {
                if line.count + data.count > PhoneConstants.pairingMaxBytes {
                    throw PhoneStreamError("the pairing line is longer than \(PhoneConstants.pairingMaxBytes) bytes; connection closed")
                }
                line.append(contentsOf: data)
            }
        }
        throw PhoneStreamError("stopped before pairing completed")
    }
}
