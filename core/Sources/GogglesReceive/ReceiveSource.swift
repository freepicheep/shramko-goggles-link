// LiveView sources for Goggles -> PC (Goggles 3 beta):
//  - UDPLiveSource (OTG / RNDIS UDP client socket without bind() to avoid Windows Firewall prompts; 15s silent limit)
//  - ADBLiveSource (verified SHA-256 ggl_lvrelay push to /data/local/tmp/ggl_lvrelay + ShareSwitch + adb exec-out)
//  - ScreencastWire (TinkerGlass Screen Cast v5 framing: HELO/INFO/FRAM/PING/QUIT + magic resync Reader)
// Ported from gui/recv/source.py and gui/recv/screencast.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesDeploy
import GogglesProtocol
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif os(Windows)
import WinSDK
#endif

public enum ReceiveSourceError: Error, Equatable, Sendable, CustomStringConvertible {
    case failed(String)
    case refused(key: String, detail: String)

    public var description: String {
        switch self {
        case .failed(let msg): msg
        case .refused(_, let detail): detail
        }
    }
}

public protocol ReceiveSource: AnyObject, Sendable {
    var name: String { get }
    var dropped: Int { get }
    func ready() -> Bool
    func open() throws
    /// Returns one whole Annex-B unit, or nil after a short poll timeout (<= 0.25 s). Throws when link ends.
    func read() throws -> [UInt8]?
    func restart() throws
    func close()
    /// Optional status hint key while waiting for video (e.g. "tile_off", "goggles_silent").
    func waitingKey() -> String
    func silentReason() -> String
}

public extension ReceiveSource {
    func waitingKey() -> String { "" }
    func silentReason() -> String { "" }
}

public enum ReceiveConstants {
    public static let gogglesHost = "192.168.60.2"
    public static let gogglesPort: UInt16 = 9003
    public static let stallSeconds = 5.0
    public static let tileHintSeconds = 4.0
    /// Measured OTG silent-answer limit (18.12.2026 Goggles 3 fw 01.00.16.00; 3.5x worst cold start).
    public static let otgAnswerSeconds = 15.0
    public static let relayRemote = "/data/local/tmp/ggl_lvrelay"
    public static let relayTmp = "/data/local/tmp/ggl_lvrelay.tmp"
    public static let relayCommand = "/data/local/tmp/ggl_lvrelay - 0 2>/dev/null"
    public static let removeRelayCommand = "rm -f /data/local/tmp/ggl_lvrelay /data/local/tmp/ggl_lvrelay.tmp"
    public static let removeTmpCommand = "rm -f /data/local/tmp/ggl_lvrelay.tmp"
    /// Pinned SHA-256 of tools/goggles-recv/lvrelay/dist/ggl_lvrelay built from lvrelay.c (NDK r26d).
    public static let relaySHA256 = "2a3f7c1bbb192fd6bef8479ae4d759b70fc3106d9049eaaf9a4694e2e35dfa7e"
}

// MARK: - Cross-Platform Connected UDP Socket (No bind() -> No Windows Firewall Prompt)

#if os(Windows)
private typealias UDPSocketFD = SOCKET
private let invalidUDPFD: UDPSocketFD = INVALID_SOCKET
#else
private typealias UDPSocketFD = Int32
private let invalidUDPFD: UDPSocketFD = -1
#endif

private enum ReceiveSockets {
    #if os(Windows)
    private static let started: Bool = {
        var data = WSADATA()
        return WSAStartup(0x0202, &data) == 0
    }()
    #endif

    static func openUDP() throws -> UDPSocketFD {
        #if os(Windows)
        guard started else { throw ReceiveSourceError.failed("WSAStartup failed") }
        let fd = socket(AF_INET, SOCK_DGRAM, Int32(IPPROTO_UDP.rawValue))
        #elseif canImport(Darwin)
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        #else
        let fd = socket(AF_INET, Int32(SOCK_DGRAM.rawValue), 0)
        #endif
        guard fd != invalidUDPFD else { throw ReceiveSourceError.failed("socket(AF_INET, SOCK_DGRAM) failed") }
        return fd
    }

    static func closeFD(_ fd: UDPSocketFD) {
        guard fd != invalidUDPFD else { return }
        #if os(Windows)
        _ = closesocket(fd)
        #else
        _ = close(fd)
        #endif
    }

    static func connectUDP(_ fd: UDPSocketFD, host: String, port: UInt16) throws {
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
                posixConnect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                #endif
            }
        }
        guard rc == 0 else {
            throw ReceiveSourceError.failed("connect(\(host):\(port)) failed")
        }
    }

    static func localIP(_ fd: UDPSocketFD) -> (ip: String, port: UInt16)? {
        var local = sockaddr_in()
        #if os(Windows)
        var len = Int32(MemoryLayout<sockaddr_in>.size)
        #else
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        #endif
        let rc: Int32 = withUnsafeMutablePointer(to: &local) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &len)
            }
        }
        guard rc == 0 else { return nil }
        var buf = [CChar](repeating: 0, count: 64)
        let ip: String = withUnsafePointer(to: &local.sin_addr) { ptr in
            #if os(Windows)
            _ = inet_ntop(AF_INET, ptr, &buf, buf.count)
            #else
            _ = inet_ntop(AF_INET, ptr, &buf, socklen_t(buf.count))
            #endif
            let bytes = buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            return String(decoding: bytes, as: UTF8.self)
        }
        return (ip, UInt16(bigEndian: local.sin_port))
    }

    /// Checks whether this PC has an address on the goggles' /24 subnet without sending any packet.
    static func linkAddress(host: String, port: UInt16) -> String? {
        guard let fd = try? openUDP() else { return nil }
        defer { closeFD(fd) }
        guard (try? connectUDP(fd, host: host, port: port)) != nil,
              let local = localIP(fd) else { return nil }
        let minePrefix = local.ip.split(separator: ".").prefix(3).joined(separator: ".")
        let theirPrefix = host.split(separator: ".").prefix(3).joined(separator: ".")
        return (!minePrefix.isEmpty && minePrefix == theirPrefix) ? local.ip : nil
    }

    static func pollReadable(_ fd: UDPSocketFD, timeoutSeconds: Double) -> Int32 {
        let ms = max(0, Int32(min(timeoutSeconds * 1000.0, Double(Int32.max / 2))))
        #if os(Windows)
        var pfd = WSAPOLLFD(fd: fd, events: Int16(POLLRDNORM), revents: 0)
        return WSAPoll(&pfd, 1, ms)
        #else
        var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        return poll(&pfd, 1, ms)
        #endif
    }

    static func sendBytes(_ fd: UDPSocketFD, _ data: [UInt8]) -> Int {
        data.withUnsafeBytes { raw in
            #if os(Windows)
            Int(send(fd, raw.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(data.count), 0))
            #else
            send(fd, raw.baseAddress!, data.count, 0)
            #endif
        }
    }

    static func recvBytes(_ fd: UDPSocketFD, maxBytes: Int = 65536) -> (bytes: [UInt8]?, refused: Bool) {
        var buf = [UInt8](repeating: 0, count: maxBytes)
        let n: Int = buf.withUnsafeMutableBytes { raw in
            #if os(Windows)
            Int(recv(fd, raw.baseAddress!.assumingMemoryBound(to: CChar.self), Int32(maxBytes), 0))
            #else
            recv(fd, raw.baseAddress!, maxBytes, 0)
            #endif
        }
        if n < 0 {
            #if os(Windows)
            let err = WSAGetLastError()
            return (nil, err == WSAECONNRESET)
            #else
            return (nil, errno == ECONNREFUSED)
            #endif
        }
        return (Array(buf[0..<n]), false)
    }

    static func setRecvBuffer(_ fd: UDPSocketFD, bytes: Int32) {
        var size = bytes
        withUnsafePointer(to: &size) { ptr in
            #if os(Windows)
            _ = ptr.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<Int32>.size) {
                setsockopt(fd, SOL_SOCKET, SO_RCVBUF, $0, Int32(MemoryLayout<Int32>.size))
            }
            #else
            _ = setsockopt(fd, SOL_SOCKET, SO_RCVBUF, ptr, socklen_t(MemoryLayout<Int32>.size))
            #endif
        }
    }
}

#if !os(Windows)
private func posixConnect(_ fd: Int32, _ addr: UnsafePointer<sockaddr>, _ len: socklen_t) -> Int32 {
    #if canImport(Darwin)
    Darwin.connect(fd, addr, len)
    #else
    Glibc.connect(fd, addr, len)
    #endif
}
#endif

// MARK: - UDPLiveSource (OTG / RNDIS)

public final class UDPLiveSource: ReceiveSource, @unchecked Sendable {
    public let name = "udp"
    public let host: String
    public let port: UInt16
    private let answerSeconds: Double
    private let clock: @Sendable () -> Double
    private let log: @Sendable (String) -> Void

    private let lock = NSLock()
    private var fd: UDPSocketFD = invalidUDPFD
    private var proto = LiveProtocol()
    private var lastRequest: Double?
    private var streaming = false
    private var openedAt: Double?
    private var heard = false
    private var refusedCount = 0
    private var silentSaid = false
    private var confirmedAt: Double?
    private var hadVideo = false
    private var mine = ""
    public private(set) var dropped = 0

    public init(
        host: String = ReceiveConstants.gogglesHost,
        port: UInt16 = ReceiveConstants.gogglesPort,
        answerSeconds: Double = ReceiveConstants.otgAnswerSeconds,
        clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.host = host
        self.port = port
        self.answerSeconds = answerSeconds
        self.clock = clock
        self.log = log
    }

    deinit { close() }

    public func ready() -> Bool {
        ReceiveSockets.linkAddress(host: host, port: port) != nil
    }

    public func open() throws {
        guard let address = ReceiveSockets.linkAddress(host: host, port: port) else {
            throw ReceiveSourceError.failed("this PC has no address on the goggles network (\(host))")
        }
        let s = try ReceiveSockets.openUDP()
        do {
            ReceiveSockets.setRecvBuffer(s, bytes: 2 * 1024 * 1024)
            try ReceiveSockets.connectUDP(s, host: host, port: port)
            guard let local = ReceiveSockets.localIP(s), local.ip == address else {
                throw ReceiveSourceError.failed("the route to \(host) no longer leaves through the goggles network (\(address))")
            }
            lock.withLock {
                fd = s
                mine = "\(local.ip):\(local.port)"
                openedAt = clock()
                heard = false
                refusedCount = 0
                silentSaid = false
                confirmedAt = nil
                hadVideo = false
            }
        } catch {
            ReceiveSockets.closeFD(s)
            throw error
        }
        try restart()
    }

    public func restart() throws {
        lock.withLock {
            proto = LiveProtocol()
            lastRequest = nil
            streaming = false
        }
    }

    public func read() throws -> [UInt8]? {
        let s = lock.withLock { fd }
        guard s != invalidUDPFD else { throw ReceiveSourceError.failed("UDP link is closed") }

        let now = clock()
        let needHandshake: Bool = lock.withLock {
            !streaming && (lastRequest == nil || now - (lastRequest ?? 0) >= 1.0)
        }
        if needHandshake {
            let hs = lock.withLock {
                lastRequest = now
                return proto.createHandshake()
            }
            _ = ReceiveSockets.sendBytes(s, hs)
        }

        if isSilent() {
            let shouldLog = lock.withLock { () -> Bool in
                if silentSaid { return false }
                silentSaid = true
                return true
            }
            if shouldLog { log(silentReason()) }
        }

        let rc = ReceiveSockets.pollReadable(s, timeoutSeconds: 0.25)
        if rc <= 0 { return nil }

        let got = ReceiveSockets.recvBytes(s)
        if got.refused {
            lock.withLock { refusedCount += 1 }
            return nil
        }
        guard let datagram = got.bytes, !datagram.isEmpty else { return nil }

        let (result, droppedDelta) = lock.withLock { () -> (LivePacketResult, Int) in
            heard = true
            let before = proto.droppedUnits
            let res = proto.accept(datagram)
            let delta = proto.droppedUnits - before
            if res.confirmed && confirmedAt == nil { confirmedAt = clock() }
            if res.video != nil {
                streaming = true
                hadVideo = true
            }
            return (res, delta)
        }
        if droppedDelta > 0 {
            lock.withLock { dropped += droppedDelta }
        }
        if let ack = result.acknowledgement {
            _ = ReceiveSockets.sendBytes(s, ack)
        }
        return result.video
    }

    private func isSilent() -> Bool {
        lock.withLock {
            guard let at = openedAt, !heard else { return false }
            return clock() - at >= answerSeconds
        }
    }

    public func waitingKey() -> String {
        if isSilent() { return "goggles_silent" }
        let tileOff = lock.withLock { () -> Bool in
            guard let at = confirmedAt, !hadVideo else { return false }
            return clock() - at >= ReceiveConstants.tileHintSeconds
        }
        return tileOff ? "tile_off" : ""
    }

    public func silentReason() -> String {
        lock.withLock {
            let secs = openedAt.map { Int(clock() - $0) } ?? 0
            let asked = mine.isEmpty ? "asked" : "asked from \(mine)"
            if refusedCount > 0 {
                return "No picture after \(secs)s (\(asked) -> \(host):\(port)): the PC was told nothing listens on that port (\(refusedCount) times)."
            }
            return "No answer from \(host):\(port) after \(secs)s (\(asked)). Check that the goggles are switched on and OTG is enabled."
        }
    }

    public func close() {
        let s: UDPSocketFD = lock.withLock {
            let old = fd
            fd = invalidUDPFD
            return old
        }
        ReceiveSockets.closeFD(s)
    }
}

// MARK: - ADBLiveSource (Goggles 3 Service Mode + Verified ggl_lvrelay + ShareSwitch)

public final class ADBLiveSource: ReceiveSource, @unchecked Sendable {
    public let name = "adb"
    private let adb: Adb
    private let relayBinary: URL
    private let expectedSHA256: String
    private let clock: @Sendable () -> Double
    private let log: @Sendable (String) -> Void

    private let lock = NSLock()
    private var share: ShareSwitch?
    private var proc: Process?
    private var stdoutHandle: FileHandle?
    private var placed = false
    private var buffer: [UInt8] = []
    private var pendingUnits: [[UInt8]] = []
    private var proto: LiveProtocol?
    private var confirmedAt: Double?
    private var hadVideo = false
    public private(set) var dropped = 0
    public private(set) var copied = false

    public init(
        adb: Adb,
        relayBinary: URL,
        expectedSHA256: String = ReceiveConstants.relaySHA256,
        clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.adb = adb
        self.relayBinary = relayBinary
        self.expectedSHA256 = expectedSHA256.lowercased()
        self.clock = clock
        self.log = log
    }

    deinit { close() }

    public func ready() -> Bool {
        FileManager.default.isReadableFile(atPath: relayBinary.path)
    }

    public static func sha256Hex(of url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        return SHA256.hash(data: data).map { byte in
            let hi = byte >> 4, lo = byte & 0x0F
            let hex: [UInt8] = [48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 97, 98, 99, 100, 101, 102]
            return String(decoding: [hex[Int(hi)], hex[Int(lo)]], as: UTF8.self)
        }.joined()
    }

    private func remoteSHA(_ remotePath: String) -> String {
        guard let out = try? adb.run("sha256sum \(remotePath) 2>/dev/null", timeout: 10) else { return "" }
        let word = out.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        return (word.count == 64) ? word.lowercased() : ""
    }

    public func open() throws {
        let localHash = try Self.sha256Hex(of: relayBinary)
        guard localHash == expectedSHA256 else {
            throw ReceiveSourceError.failed("relay binary SHA-256 mismatch (got \(localHash), expected \(expectedSHA256))")
        }

        // Mark placed BEFORE copying so a failed open cleans up any partial file.
        lock.withLock { placed = true }
        do {
            if remoteSHA(ReceiveConstants.relayRemote) != expectedSHA256 {
                do {
                    try adb.push(relayBinary, to: ReceiveConstants.relayTmp)
                } catch {
                    _ = try? adb.uninterrupted().run(ReceiveConstants.removeTmpCommand, timeout: 10)
                    throw ReceiveSourceError.failed("pushing relay failed: \(error)")
                }
                let got = remoteSHA(ReceiveConstants.relayTmp)
                guard got == expectedSHA256 else {
                    _ = try? adb.uninterrupted().run(ReceiveConstants.removeTmpCommand, timeout: 10)
                    throw ReceiveSourceError.failed("relay arrived damaged on the goggles (sha256 \(got.isEmpty ? "unreadable" : got))")
                }
                _ = try adb.run("mv -f \(ReceiveConstants.relayTmp) \(ReceiveConstants.relayRemote)", timeout: 10)
                lock.withLock { copied = true }
            }
            _ = try adb.run("chmod 755 \(ReceiveConstants.relayRemote)", timeout: 10)

            let sw = ShareSwitch(shell: adb.uninterrupted(), log: log)
            lock.withLock { share = sw }
            _ = sw.switchOn()

            try startRelay()
        } catch {
            close()
            throw error
        }
    }

    private func startRelay() throws {
        let started = try adb.startExecOut(ReceiveConstants.relayCommand)
        lock.withLock {
            proc = started.process
            stdoutHandle = started.stdout
            buffer.removeAll(keepingCapacity: true)
            pendingUnits.removeAll(keepingCapacity: true)
            proto = nil
            confirmedAt = nil
        }
    }

    public func restart() throws {
        stopRelay()
        try startRelay()
    }

    public func read() throws -> [UInt8]? {
        if let next = lock.withLock({ pendingUnits.isEmpty ? nil : pendingUnits.removeFirst() }) {
            return next
        }
        guard let handle = lock.withLock({ stdoutHandle }) else {
            throw ReceiveSourceError.failed("the relay is not running")
        }
        let chunk = handle.availableData
        if chunk.isEmpty {
            throw ReceiveSourceError.failed("the relay on the goggles ended (adb exec-out closed)")
        }
        let datagrams: [[UInt8]] = try lock.withLock {
            buffer.append(contentsOf: chunk)
            let split = try splitLiveDatagrams(buffer)
            if split.consumed > 0 { buffer.removeFirst(split.consumed) }
            return split.datagrams
        }
        for dg in datagrams {
            accept(dg)
        }
        return lock.withLock { pendingUnits.isEmpty ? nil : pendingUnits.removeFirst() }
    }

    private func accept(_ datagram: [UInt8]) {
        lock.withLock {
            if proto == nil, datagram.count >= 4 {
                let sid = UInt16(datagram[2]) | (UInt16(datagram[3]) << 8)
                proto = LiveProtocol(session: sid)
            }
            guard let p = proto else { return }
            let before = p.droppedUnits
            let res = p.accept(datagram)
            dropped += p.droppedUnits - before
            if res.confirmed && confirmedAt == nil { confirmedAt = clock() }
            if let video = res.video {
                hadVideo = true
                pendingUnits.append(video)
            }
        }
    }

    public func waitingKey() -> String {
        lock.withLock {
            guard let at = confirmedAt, !hadVideo, clock() - at >= ReceiveConstants.tileHintSeconds else { return "" }
            return "tile_off"
        }
    }

    private func stopRelay() {
        let (p, h) = lock.withLock { () -> (Process?, FileHandle?) in
            let oldP = proc; proc = nil
            let oldH = stdoutHandle; stdoutHandle = nil
            return (oldP, oldH)
        }
        if let p, p.isRunning {
            p.terminate()
            p.waitUntilExit()
        }
        try? h?.close()
    }

    public func close() {
        stopRelay()
        let (sw, shouldRemove) = lock.withLock { () -> (ShareSwitch?, Bool) in
            let oldSW = share; share = nil
            let rem = placed; placed = false
            return (oldSW, rem)
        }
        sw?.switchBack()
        if shouldRemove {
            _ = try? adb.uninterrupted().run(ReceiveConstants.removeRelayCommand, timeout: 10)
        }
    }
}

// MARK: - TinkerGlass Screen Cast v5 Wire Format (gui/recv/screencast.py)

public enum ScreencastWire {
    public static let version: UInt32 = 5
    public static let pixfmtH264: UInt32 = 1
    public static let pixfmtNV12: UInt32 = 2
    public static let infoBodyLength = 24
    public static let framHeaderLength = 12
    public static let maxRecordLength = 16 * 1024 * 1024

    public static func record(tag: String, body: [UInt8] = []) -> [UInt8] {
        precondition(tag.utf8.count == 4)
        var out: [UInt8] = []
        out.reserveCapacity(8 + body.count)
        let len = UInt32(4 + body.count).bigEndian
        withUnsafeBytes(of: len) { out.append(contentsOf: $0) }
        out.append(contentsOf: tag.utf8)
        out.append(contentsOf: body)
        return out
    }

    public static func hello(nonce: UInt32, pixfmt: UInt32 = pixfmtH264, scale: UInt32 = 0, fps: UInt32 = 0) -> [UInt8] {
        var body: [UInt8] = []
        for v in [version, nonce, pixfmt, scale, fps] {
            withUnsafeBytes(of: v.bigEndian) { body.append(contentsOf: $0) }
        }
        return record(tag: "HELO", body: body)
    }

    public static func ping(pcMicroseconds: UInt64) -> [UInt8] {
        var body: [UInt8] = []
        withUnsafeBytes(of: pcMicroseconds.bigEndian) { body.append(contentsOf: $0) }
        return record(tag: "PING", body: body)
    }

    public static func quit() -> [UInt8] { record(tag: "QUIT") }

    public struct Record: Equatable, Sendable {
        public let tag: String
        public let body: [UInt8]
    }

    /// Synchronizes on this session's `INFO` magic header and yields framed records.
    public final class Reader: @unchecked Sendable {
        public let magic: [UInt8]
        private var buf: [UInt8] = []
        public private(set) var synced = false
        public private(set) var skipped = 0

        public init(nonce: UInt32) {
            var m: [UInt8] = []
            withUnsafeBytes(of: UInt32(4 + ScreencastWire.infoBodyLength).bigEndian) { m.append(contentsOf: $0) }
            m.append(contentsOf: "INFO".utf8)
            withUnsafeBytes(of: ScreencastWire.version.bigEndian) { m.append(contentsOf: $0) }
            withUnsafeBytes(of: nonce.bigEndian) { m.append(contentsOf: $0) }
            self.magic = m
        }

        public func feed(_ chunk: [UInt8]) throws -> [Record] {
            buf.append(contentsOf: chunk)
            if !synced {
                guard let idx = findMagic() else {
                    let keep = min(buf.count, magic.count - 1)
                    skipped += buf.count - keep
                    if buf.count > keep { buf.removeFirst(buf.count - keep) }
                    return []
                }
                skipped += idx
                if idx > 0 { buf.removeFirst(idx) }
                synced = true
            }
            var out: [Record] = []
            while buf.count >= 4 {
                let len = Int(UInt32(buf[0]) << 24 | UInt32(buf[1]) << 16 | UInt32(buf[2]) << 8 | UInt32(buf[3]))
                guard len >= 4, len <= ScreencastWire.maxRecordLength else {
                    throw ReceiveSourceError.failed("invalid screencast record length \(len)")
                }
                guard buf.count >= 4 + len else { break }
                let tag = String(decoding: buf[4..<8], as: UTF8.self)
                let body = Array(buf[8..<(4 + len)])
                buf.removeFirst(4 + len)
                out.append(Record(tag: tag, body: body))
            }
            return out
        }

        private func findMagic() -> Int? {
            guard buf.count >= magic.count else { return nil }
            for i in 0...(buf.count - magic.count) {
                if buf[i..<(i + magic.count)].elementsEqual(magic) { return i }
            }
            return nil
        }
    }
}
