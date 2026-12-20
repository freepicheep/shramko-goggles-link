// Dual-listener loopback TCP relay for `eyepiece_bridge -R` (adb reverse) <-> sender.
// Ported from eyepiece-pc/reverse_relay.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public final class ReverseRelay: @unchecked Sendable {
    private let devListener: PhoneTCPListener
    private let pcListener: PhoneTCPListener
    private let readyFile: URL?
    private let log: @Sendable (String) -> Void
    private let lock = NSLock()
    private var stopped = false
    private var devConn: PhoneTCPConnection?
    private var pcConn: PhoneTCPConnection?
    private let done = DispatchGroup()

    public var devPort: UInt16 { devListener.boundPort }
    public var pcPort: UInt16 { pcListener.boundPort }

    /// Binds both loopback listeners immediately so callers never race the bind.
    public init(
        devPort: UInt16 = 19000,
        pcPort: UInt16 = 19001,
        readyFile: URL? = nil,
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) throws {
        self.devListener = try PhoneTCPListener(address: "127.0.0.1", port: devPort, backlog: 1)
        do {
            self.pcListener = try PhoneTCPListener(address: "127.0.0.1", port: pcPort, backlog: 1)
        } catch {
            self.devListener.close()
            throw error
        }
        self.readyFile = readyFile
        self.log = log
        log("LISTENING dev=127.0.0.1:\(devListener.boundPort) pc=127.0.0.1:\(pcListener.boundPort)")
        done.enter()
        let thread = Thread { [weak self] in
            self?.serve()
        }
        thread.name = "GogglesPhone.ReverseRelay"
        thread.start()
    }

    public func stop() {
        let (dc, pc) = lock.withLock { () -> (PhoneTCPConnection?, PhoneTCPConnection?) in
            stopped = true
            let d = devConn; devConn = nil
            let p = pcConn; pcConn = nil
            return (d, p)
        }
        dc?.close()
        pc?.close()
        devListener.close()
        pcListener.close()
    }

    public func waitUntilFinished(timeoutSeconds: Double = 5.0) -> Bool {
        done.wait(timeout: .now() + timeoutSeconds) == .success
    }

    private func isStopped() -> Bool { lock.withLock { stopped } }

    private func acceptUntilStopped(_ srv: PhoneTCPListener) -> PhoneTCPConnection? {
        while !isStopped() {
            do {
                return try srv.accept(timeoutSeconds: 0.1)
            } catch PhoneSocketError.timedOut {
                continue
            } catch {
                return nil
            }
        }
        return nil
    }

    private func serve() {
        defer {
            stop()
            done.leave()
        }
        guard let cDev = acceptUntilStopped(devListener) else { return }
        lock.withLock { devConn = cDev }
        log("DEV_CONNECTED \(cDev.peerAddress)")
        if let readyFile {
            try? Data("1".utf8).write(to: readyFile, options: .atomic)
        }

        guard let cPC = acceptUntilStopped(pcListener) else { return }
        lock.withLock { pcConn = cPC }
        log("PC_CONNECTED \(cPC.peerAddress)")

        let pipeGroup = DispatchGroup()
        pipeGroup.enter()
        Thread { [weak self] in
            self?.pipe(name: "DEV->PC", src: cDev, dst: cPC)
            pipeGroup.leave()
        }.start()

        pipeGroup.enter()
        Thread { [weak self] in
            self?.pipe(name: "PC->DEV", src: cPC, dst: cDev)
            pipeGroup.leave()
        }.start()

        pipeGroup.wait()
        log("RELAY_DONE")
    }

    private func pipe(name: String, src: PhoneTCPConnection, dst: PhoneTCPConnection) {
        var total = 0
        defer { dst.shutdownWrite() }
        while !isStopped() {
            do {
                let data = try src.read(maxBytes: 65536, timeoutSeconds: 0.25)
                if data.isEmpty {
                    log("\(name): EOF total=\(total)")
                    break
                }
                try dst.writeAll(data)
                total += data.count
            } catch PhoneSocketError.timedOut {
                continue
            } catch {
                log("\(name): ERR \(error) total=\(total)")
                break
            }
        }
    }
}
