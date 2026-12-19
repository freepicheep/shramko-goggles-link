// The goggles' SELinux protection: switched to permissive for the receiver, and back to enforcing after it.
//
// Device-safety rule 4. The address comes from the table for this firmware, or a search of the kernel's
// data finds exactly one place that looks right. The 4 bytes there are read right before the write and must
// be the expected ones. Then exactly one byte is written and read back. A byte that does not read back ends
// every further write: here, in the watchdog on the goggles, and in later runs until the goggles restart.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

enum SELinux {
    /// Physical address of the kernel's selinux_state per firmware; the enforcing byte is the second one.
    static let knownAddresses: [String: UInt64] = ["01.00.1400": 0x17B6648]
    /// disabled=0, enforcing=1 or 0, checkreqprot=0, initialized=1, read as one little-endian word.
    static let enforcing: UInt64 = 0x0100_0100
    static let permissive: UInt64 = 0x0100_0000

    static let query = "getenforce 2>/dev/null; cat /sys/fs/selinux/enforce 2>/dev/null"
    /// Reads through a few MB, so the kernel's old cached copy of the byte is dropped.
    static let cacheNudge = "busybox dd if=/dev/zero of=/dev/null bs=4M count=8 2>/dev/null"

    static func saysPermissive(_ answer: String) -> Bool {
        answer.lowercased().contains("permissive") || answer.trimmed.hasSuffix("0")
    }

    /// The states an answer names, whole lines only: adb's own error text never counts.
    static func states(in answer: String) -> Set<UInt64> {
        Set(answer.lines.compactMap { line in
            switch line.trimmed.lowercased() {
            case "enforcing", "1": enforcing
            case "permissive", "0": permissive
            default: nil
            }
        })
    }

    /// What was found and read, for the log.
    struct Report {
        var firmware: String?
        var source = "table"
        var matches: Int?
        var address: UInt64?
        var read: String?
        var candidates: String?
        var answer: String?
        var readBack: String?

        var line: String {
            [("firmware", firmware ?? "unknown"), ("source", source), ("matches", matches.map(String.init)),
             ("address", address.map { hex($0) }), ("read", read), ("candidates", candidates), ("answer", answer),
             ("read_back", readBack)]
                .compactMap { key, value in value.map { "\(key)=\($0)" } }.joined(separator: ", ")
        }
    }

    /// Every place in a copy of kernel memory that has the shape of selinux_state:
    ///     bool disabled=0, enforcing, checkreqprot, initialized=1, policycap[...], (padding), *avc, *ss
    static func places(in memory: [UInt8], enforcing: UInt8) -> [Int] {
        guard memory.count > 64 else { return [] }
        func pointer(_ at: Int) -> UInt64? {
            let value = (0..<8).reduce(UInt64(0)) { $0 | UInt64(memory[at + $1]) << (8 * UInt64($1)) }
            return value >> 48 == 0xFFFF && value & 7 == 0 && value < 0xFFFF_FFFF_FFFF_F000 ? value : nil
        }
        return stride(from: 0, to: memory.count - 64, by: 4).filter { at in
            guard memory[at + 3] == 1, memory[at] == 0, memory[at + 1] == enforcing, memory[at + 2] <= 1 else { return false }
            for count in 4...12 {
                let end = at + 4 + count
                guard memory[end - 1] <= 1, count > 4 || memory[(at + 4)..<end].allSatisfy({ $0 <= 1 }) else { return false }
                let pointers = (end + 7) & ~7
                guard memory[end..<pointers].allSatisfy({ $0 == 0 }) else { continue }
                if let avc = pointer(pointers), let ss = pointer(pointers + 8), avc != ss { return true }
            }
            return false
        }
    }
}

extension Receiver {
    enum PermissiveOutcome { case permissive, refused, wentSilent }

    struct MemoryRead {
        let value: UInt64?
        let answer: String
    }

    /// The value at a physical address. Read-only.
    func readMemory(_ address: UInt64, bits: Int) throws(Interrupted) -> MemoryRead {
        let answer = try shell.run("busybox devmem \(hex(address)) \(bits) 2>/dev/null").trimmed
        let last = (answer.words.last ?? "").lowercased()
        return MemoryRead(value: UInt64(last.hasPrefix("0x") ? String(last.dropFirst(2)) : last, radix: 16), answer: answer)
    }

    /// Like "01.00.1400", from any property whose name has "version" in it. Nil when none looks like one.
    func readFirmware(timeout: Double = 20) throws(Interrupted) -> String? {
        for line in try shell.run("getprop 2>/dev/null", timeout: timeout).lines {
            guard let match = line.prefixMatch(of: /\s*\[([^\]]*)\]:\s*\[([^\]]*)\]/), match.1.contains("version") else { continue }
            let value = String(match.2).trimmed
            if value.wholeMatch(of: /\d{2}\.\d{2}\.\d{4}/) != nil { return value }
        }
        return nil
    }

    struct Search {
        let addresses: [UInt64]
        /// Size of the memory copy, nil when none was asked for.
        let copied: Int?
    }

    private static let smallestCopy = 4 << 20

    /// Copies the kernel's data area out and looks for the SELinux state in it. Read-only.
    func searchSELinuxState(enforcing: UInt8 = 1, timeout: Double? = nil) throws(Interrupted) -> Search {
        let table = try shell.run("cat /proc/iomem", timeout: timeout ?? 60)
        // While SELinux is enforcing /proc/iomem cannot be read: then the low memory where this chip's
        // kernel image sits. The copy may stop early at a reserved area; what came before is still searched.
        var start: UInt64 = 0x80000, end: UInt64 = 0x2000000
        if let match = table.firstMatch(of: /([0-9a-fA-F]+)-([0-9a-fA-F]+)\s*:\s*Kernel data/),
           let first = UInt64(match.1, radix: 16), let last = UInt64(match.2, radix: 16), last < 1 << 48 {
            start = first & ~0xFFF
            end = (last + 0x1000) & ~0xFFF
        }
        guard start != 0, start < end, end - start <= 64 << 20 else { return Search(addresses: [], copied: nil) }
        let copy = try shell.readBytes("busybox dd if=/dev/mem bs=4096 skip=\(start / 4096) count=\((end - start) / 4096) 2>/dev/null",
                                       timeout: timeout ?? 120)
        guard copy.count >= Self.smallestCopy else { return Search(addresses: [], copied: copy.count) }
        return Search(addresses: SELinux.places(in: copy, enforcing: enforcing).map { start + UInt64($0) }, copied: copy.count)
    }

    private func refuseSELinux(_ report: SELinux.Report, _ why: String) {
        log("      SELinux not touched: \(why)")
        log("SELinux report (nothing written): " + report.line)
    }

    /// The address for this firmware, or nil after a logged refusal. Read-only.
    private func findAddress(enforcing: UInt8) throws(Interrupted) -> (UInt64?, SELinux.Report, Search?) {
        var report = SELinux.Report(firmware: try readFirmware())
        if !options.alwaysSearches, let known = report.firmware.flatMap({ SELinux.knownAddresses[$0] }) {
            report.address = known
            return (known, report, nil)
        }
        let search = try searchSELinuxState(enforcing: enforcing)
        report.source = "search"
        report.matches = search.addresses.count
        report.candidates = search.addresses.map { hex($0) }.joined(separator: " ")
        guard search.addresses.count == 1 else {
            refuseSELinux(report, "the search found \(search.addresses.count) places that look like the SELinux state, "
                          + "need exactly one")
            return (nil, report, search)
        }
        report.address = search.addresses[0]
        return (search.addresses[0], report, search)
    }

    /// The goggles were permissive before this session: an earlier run never reached its stop, or something
    /// else did it. Enforcing is their own state, so this session takes the restore over, if the address
    /// passes the same checks as for a write.
    private func adoptPermissive() throws(Interrupted) -> Bool {
        var (address, report, _) = try findAddress(enforcing: 0)
        let word = if let address { try readMemory(address, bits: 32).value } else { UInt64?.none }
        if let address, word == SELinux.permissive {
            update { ($0.selinuxAddress, $0.owesEnforcing) = (address, true) }
            log("      SELinux was already permissive (cause not known); state at \(hex(address)) "
                + "is set back to enforcing when this run ends")
            return true
        }
        update { $0.cannotRestore = true }
        report.read = hex(word, digits: 8)
        log("SELinux report (already permissive, nothing written): " + report.line)
        return false
    }

    /// Switches SELinux to permissive, then waits until the kernel sees it: the write goes past the kernel's
    /// cached copy, so it can still say Enforcing for a while.
    /// - Parameter restoreGoesToWatchdog: hand the restore to the watchdog the moment it is owed.
    func makePermissive(restoreGoesToWatchdog: Bool) throws -> PermissiveOutcome {
        func handOver() throws(Interrupted) {
            if restoreGoesToWatchdog { try writeRestoreFile() }
        }
        let before = try shell.run(SELinux.query)
        if SELinux.saysPermissive(before) {
            let s = state
            if !s.owesEnforcing, !s.isBlocked, try adoptPermissive() { try handOver() }
            return .permissive
        }
        guard !state.isBlocked else {
            throw SetupFailure(.stoppedForSafety, "an earlier SELinux write in this session did not read back; "
                               + "no further writes. Power the goggles off and on.")
        }
        /// No answer from goggles that had answered just before is a silence, not an unsupported firmware.
        func silentBeforeWrite() -> PermissiveOutcome {
            guard !SELinux.states(in: before).isEmpty else { return .refused }
            log("      " + Texts.goggleSilent)
            return .wentSilent
        }
        var (found, report, search) = try findAddress(enforcing: 1)
        guard let address = found else {
            if let copied = search?.copied, copied < Self.smallestCopy {
                log("      the /dev/mem copy for the search ended after \(copied) bytes (it needs \(Self.smallestCopy))")
                return silentBeforeWrite()
            }
            return .refused
        }
        let word = try readMemory(address, bits: 32)
        report.read = hex(word.value, digits: 8)
        switch word.value {
        case SELinux.enforcing:
            break
        case SELinux.permissive:
            refuseSELinux(report, "the bytes at the SELinux address say permissive but the kernel says enforcing")
            return .refused
        case nil where AdbLost.isNoAnswer(word.answer):
            report.answer = Self.quoted(word.answer)
            refuseSELinux(report, "the goggles gave no answer to the read of the SELinux address")
            return silentBeforeWrite()
        default:
            refuseSELinux(report, "the bytes at the SELinux address are not the expected ones")
            return .refused
        }

        log("      SELinux state at \(hex(address)) (\(report.source), firmware \(report.firmware ?? "unknown")): one byte write")
        // Owed from just before the write: a pulled cable during it must still find the restore in place.
        // Early is harmless, because every restore reads the 4 bytes first.
        update { ($0.selinuxAddress, $0.owesEnforcing) = (address, true) }
        try handOver()
        _ = try shell.run("busybox devmem \(hex(address + 1)) 8 0x00")
        let back = try readMemory(address + 1, bits: 8)
        guard back.value == 0 else { throw try blockAfterMismatch(back, report, handOver: handOver) }
        return try waitUntilPermissive(before: before)
    }

    private func blockAfterMismatch(_ back: MemoryRead, _ found: SELinux.Report,
                                    handOver: () throws(Interrupted) -> Void) throws(Interrupted) -> SetupFailure {
        var report = found
        update { $0.isBlocked = true }
        try handOver()                                                  // blocked: the restore file goes away
        _ = try shell.run("echo blocked > \(Watchdog.state)")           // remembered until the goggles restart
        report.readBack = hex(back.value, digits: 2)
        if back.value == nil {
            update { $0.blockedWithoutAnswer = true }
            log("SELinux report (no answer to the read-back): \(report.line), answer=\(Self.quoted(back.answer))")
            log(Texts.goggleSilent)
            return SetupFailure(.stoppedForSafety, Texts.goggleSilent)
        }
        log("SELinux report (read-back mismatch): " + report.line)
        log(Texts.recovery)
        return SetupFailure(.stoppedForSafety, "the SELinux byte did not read back as 0 after the write "
                            + "(\(report.readBack ?? "")); no second write is made")
    }

    private func waitUntilPermissive(before: String) throws(Interrupted) -> PermissiveOutcome {
        let start = clock.now
        var last: String?
        while clock.now - start < 30 {
            let answer = try shell.run(SELinux.query)
            if SELinux.saysPermissive(answer) {
                log("      permissive after \(decimal(clock.now - start, places: 1)) s")
                return .permissive
            }
            last = answer
            _ = try shell.run(SELinux.cacheNudge)
            try clock.sleep(0.5)
        }
        guard let last else { return .refused }
        log("      SELinux after the write, last answer: " + Self.quoted(last))
        guard !SELinux.states(in: before).isEmpty, SELinux.states(in: last).isEmpty else { return .refused }
        log("      " + Texts.goggleSilent)
        return .wentSilent
    }

    /// Checks, at the end of a session, that SELinux is back to enforcing. Reads only: the watchdog on the
    /// goggles is the one that writes it. The single exception is a session no watchdog ever guarded.
    func checkEnforcing() throws(Interrupted) {
        let s = state
        guard s.owesEnforcing, let address = s.selinuxAddress else {
            if s.cannotRestore {
                tellRecovery("SELinux stays permissive: it was permissive when this run began and its "
                             + "state could not be checked well enough to set it back.")
            } else {
                log("      SELinux: this session did not change it; nothing written")
            }
            return
        }
        guard !s.isBlocked else {
            if s.blockedWithoutAnswer {
                log(Texts.silentBlock)
                warn?(Texts.silentBlock)
            } else {
                tellRecovery("SELinux: an earlier write did not read back; nothing written.")
            }
            return
        }
        let word = try readMemory(address, bits: 32).value
        if word == SELinux.enforcing {
            log("      SELinux state at \(hex(address)) reads enforcing; nothing written")
            update { $0.owesEnforcing = false }
        } else if word != SELinux.permissive {
            log("SELinux report (nothing written): address=\(hex(address)), read=\(hex(word, digits: 8)), "
                + "expected the permissive value")
            let states = SELinux.states(in: try shell.run(SELinux.query))
            if states == [SELinux.enforcing] {
                update { $0.owesEnforcing = false }
            } else if states == [SELinux.permissive] {
                tellRecovery("SELinux stays permissive: its state did not read as expected, so it was not touched.")
            } else {        // doubt is not enforcing: the restore stays owed
                tellRecovery("SELinux: its state could not be read, so this PC cannot tell whether it is back "
                             + "to enforcing; nothing was written.")
            }
        } else if s.awaitsWatchdog {
            try restoreWithoutWatchdog(address)
        } else {
            update { $0.isBlocked = true }
            log("SELinux report (nothing written): address=\(hex(address)) still reads permissive after the stop")
            tellRecovery("SELinux: the watchdog on the goggles did not set it back; the PC writes nothing.")
        }
    }

    /// No watchdog of this session ever watched, so nobody else can set SELinux back. One byte, read back,
    /// under the same rule as the write that switched it.
    private func restoreWithoutWatchdog(_ address: UInt64) throws(Interrupted) {
        log("      SELinux state at \(hex(address)): no watchdog ran in this session, so this PC sets it back (one byte write)")
        _ = try shell.run("busybox devmem \(hex(address + 1)) 8 0x01")
        let back = try readMemory(address + 1, bits: 8).value
        if back == 1 {
            update { ($0.owesEnforcing, $0.awaitsWatchdog) = (false, false) }
            log("      SELinux state at \(hex(address)) reads enforcing again (written by this PC, read back)")
            return
        }
        update { $0.isBlocked = true }
        _ = try shell.run("echo blocked > \(Watchdog.state)")
        log("SELinux report (read-back mismatch): address=\(hex(address)), read_back=\(hex(back, digits: 2)); no second write")
        tellRecovery("SELinux: the write that sets it back did not read back; nothing more is written.")
    }

    /// An answer for the log: one line, quoted, at most 120 characters.
    static func quoted(_ answer: String) -> String {
        let text = answer.prefix(120)
        let mark = text.contains("'") && !text.contains("\"") ? "\"" : "'"
        return mark + text.map { character -> String in
            switch character {
            case "\n": "\\n"
            case "\r\n": "\\r\\n"
            case "\t": "\\t"
            default: String(character)
            }
        }.joined() + mark
    }
}

func decimal(_ value: Double, places: Int) -> String { String(format: "%.\(places)f", value) }
