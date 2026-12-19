// Tests for StrictJSON, Ed25519 ChannelStore, ZipArchive security checks and PackageStore.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol
import Testing
@testable import GogglesAnalog

#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

private func tempDir(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("sgl-analog-\(name)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

/// Builds a minimal uncompressed (stored) or raw-deflated ZIP archive for testing.
struct ZipBuilder {
    struct Item {
        let name: String
        let data: Data
        let method: UInt16
        let flags: UInt16
        let extAttr: UInt32
        let extra: Data
        let localNameOverride: String?
        let localExtraOverride: Data?
        let uncompSizeOverride: UInt32?
    }

    var items: [Item] = []

    mutating func add(
        _ name: String,
        data: Data = Data(),
        method: UInt16 = 0,
        flags: UInt16 = 0x0800,
        extAttr: UInt32 = 0o100644 << 16,
        extra: Data = Data(),
        localNameOverride: String? = nil,
        localExtraOverride: Data? = nil,
        uncompSizeOverride: UInt32? = nil
    ) {
        items.append(Item(
            name: name, data: data, method: method, flags: flags, extAttr: extAttr,
            extra: extra, localNameOverride: localNameOverride, localExtraOverride: localExtraOverride,
            uncompSizeOverride: uncompSizeOverride
        ))
    }

    func build() -> Data {
        var out = Data()
        var central = Data()
        func appendU16(_ d: inout Data, _ v: UInt16) {
            d.append(UInt8(v & 0xFF)); d.append(UInt8(v >> 8))
        }
        func appendU32(_ d: inout Data, _ v: UInt32) {
            d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF))
            d.append(UInt8((v >> 16) & 0xFF)); d.append(UInt8((v >> 24) & 0xFF))
        }
        for item in items {
            let offset = UInt32(out.count)
            let nameBytes = Data(item.name.utf8)
            let localNameBytes = Data((item.localNameOverride ?? item.name).utf8)
            let localExtra = item.localExtraOverride ?? item.extra
            let crc = ZipArchive.crc32(Array(item.data))
            let compData: Data
            if item.method == 8 {
                // Single final uncompressed DEFLATE block (BTYPE=00)
                var d = Data([0x01])
                let len = UInt16(item.data.count)
                appendU16(&d, len)
                appendU16(&d, len ^ 0xFFFF)
                d.append(item.data)
                compData = d
            } else {
                compData = item.data
            }
            let uncompSize = item.uncompSizeOverride ?? UInt32(item.data.count)

            // Local file header
            appendU32(&out, 0x0403_4B50)
            appendU16(&out, 20)
            appendU16(&out, item.flags)
            appendU16(&out, item.method)
            appendU16(&out, 0); appendU16(&out, 0)
            appendU32(&out, crc)
            appendU32(&out, UInt32(compData.count))
            appendU32(&out, uncompSize)
            appendU16(&out, UInt16(localNameBytes.count))
            appendU16(&out, UInt16(localExtra.count))
            out.append(localNameBytes)
            out.append(localExtra)
            out.append(compData)

            // Central directory header
            appendU32(&central, 0x0201_4B50)
            appendU16(&central, 0x031E); appendU16(&central, 20)
            appendU16(&central, item.flags)
            appendU16(&central, item.method)
            appendU16(&central, 0); appendU16(&central, 0)
            appendU32(&central, crc)
            appendU32(&central, UInt32(compData.count))
            appendU32(&central, uncompSize)
            appendU16(&central, UInt16(nameBytes.count))
            appendU16(&central, UInt16(item.extra.count))
            appendU16(&central, 0); appendU16(&central, 0); appendU16(&central, 0)
            appendU32(&central, item.extAttr)
            appendU32(&central, offset)
            central.append(nameBytes)
            central.append(item.extra)
        }
        let cdOffset = UInt32(out.count)
        out.append(central)
        appendU32(&out, 0x0605_4B50)
        appendU16(&out, 0); appendU16(&out, 0)
        appendU16(&out, UInt16(items.count)); appendU16(&out, UInt16(items.count))
        appendU32(&out, UInt32(central.count))
        appendU32(&out, cdOffset)
        appendU16(&out, 0)
        return out
    }
}

@Suite("StrictJSON")
struct StrictJSONTests {
    @Test func rejectsBOMNonASCIIDuplicatesAndNonFinite() {
        #expect(throws: StrictJSONError.byteOrderMark) {
            try StrictJSON.parse(Data([0xEF, 0xBB, 0xBF, 0x7B, 0x7D]), asciiOnly: true)
        }
        #expect(throws: StrictJSONError.notASCII) {
            try StrictJSON.parse(Data("{\"a\":\"ü\"}".utf8), asciiOnly: true)
        }
        #expect(throws: StrictJSONError.duplicateKey("k")) {
            try StrictJSON.parse("{\"k\":1,\"k\":2}", asciiOnly: true)
        }
        #expect(throws: StrictJSONError.self) {
            try StrictJSON.parse("{\"x\":NaN}", asciiOnly: true)
        }
        #expect(throws: StrictJSONError.self) {
            try StrictJSON.parse("{\"x\":Infinity}", asciiOnly: true)
        }
    }

    @Test func distinguishesIntFromFloatAndBool() throws {
        let doc = try StrictJSON.parse("{\"i\":42,\"f\":42.0,\"b\":true}", asciiOnly: true)
        #expect(doc["i"]?.intValue == 42)
        #expect(doc["f"]?.intValue == nil)
        #expect(doc["f"]?.doubleValue == 42.0)
        #expect(doc["b"]?.intValue == nil)
        #expect(doc["b"]?.boolValue == true)
    }
}

@Suite("ChannelStore signing, rollback and withdrawals")
struct ChannelStoreTests {
    private func makeChannel(serial: Int64, version: String = "v0.5.2-alpha", modes: [String] = ["temporary", "permanent"],
                             status: String = "recommended", sha: String = String(repeating: "a", count: 64),
                             contract: Int64 = 1, extraModelWithdrawnSHA: String? = nil) -> Data {
        var fws: [JSONValue] = [
            .object([
                "name": .string("01.00.1600"),
                "incremental": .string("38460"),
                "versions": .array([
                    .object([
                        "version": .string(version),
                        "status": .string(status),
                        "modes": .array(modes.map(JSONValue.string)),
                        "zip_url": .string("https://github.com/AndriiShramko/shramko-analog-fpv-link/releases/download/\(version)/pkg.zip"),
                        "zip_size": .int(1024),
                        "zip_sha256": .string(sha),
                        "entry": .object(["kind": .string("python"), "path": .string("pkg/analog_cli.py"), "protocol": .string("menu-cli/1")]),
                        "adb_version": .string("37.0.3-16887417"),
                        "writes": .array([.string("/vendor/tinkerglass/")]),
                    ]),
                ]),
            ]),
        ]
        if let wsha = extraModelWithdrawnSHA {
            fws.append(.object([
                "model": .string("n3"),
                "name": .string("01.00.0900"),
                "incremental": .string("11111"),
                "versions": .array([
                    .object([
                        "version": .string("v0.1"),
                        "status": .string("withdrawn"),
                        "modes": .array([.string("temporary")]),
                        "zip_sha256": .string(wsha),
                    ]),
                ]),
            ]))
        }
        let doc: JSONValue = .object([
            "type": .string("shramko-analog-channel"),
            "contract": .int(contract),
            "serial": .int(serial),
            "published": .string("2026-12-19T00:00:00Z"),
            "firmwares": .array(fws),
        ])
        return StrictJSON.encode(doc, pretty: true, asciiOnly: true)
    }

    private func sign(_ data: Data, with key: Curve25519.Signing.PrivateKey) throws -> Data {
        var msg = AnalogChannelConstants.sigPrefix
        msg.append(data)
        return try key.signature(for: msg)
    }

    @Test func enforcesEd25519PermanentSignerRollbackAndStickyWithdrawn() throws {
        let dir = try tempDir("channel")
        defer { try? FileManager.default.removeItem(at: dir) }

        let mainKey = Curve25519.Signing.PrivateKey()
        let laptopKey = Curve25519.Signing.PrivateKey()
        let keys = [
            "mainpc-2026-12": mainKey.publicKey.rawRepresentation,
            "laptop-2026-12": laptopKey.publicKey.rawRepresentation,
        ]

        // 1. Laptop key CANNOT sign a permanent version
        let permBytes = makeChannel(serial: 1, modes: ["temporary", "permanent"])
        let laptopSig = try sign(permBytes, with: laptopKey)
        #expect(throws: ChannelError.self) {
            try AnalogChannel.checkBytes(data: permBytes, sig: laptopSig, keys: keys)
        }

        // 2. Laptop key CAN sign a temporary-only version
        let tempBytes = makeChannel(serial: 1, modes: ["temporary"])
        let tempSig = try sign(tempBytes, with: laptopKey)
        let ch1 = try AnalogChannel.checkBytes(data: tempBytes, sig: tempSig, keys: keys)
        #expect(ch1.signer == "laptop-2026-12")

        // 3. Main PC key signs serial 2 with a withdrawal on another model (F2)
        let badSHA = String(repeating: "f", count: 64)
        let s2Bytes = makeChannel(serial: 2, modes: ["temporary", "permanent"], extraModelWithdrawnSHA: badSHA)
        let s2Sig = try sign(s2Bytes, with: mainKey)

        let payload = Locked<(Data, Data)>((s2Bytes, s2Sig))
        let store = ChannelStore(
            baseDirectory: dir, keys: keys,
            fetch: { url, _ in
                let p = payload.value
                return url.hasSuffix(".sig") ? p.1 : p.0
            },
            clock: { 1_766_000_000 },
            gglVersion: "1.7.1", adbVersion: "37.0.3-16887417"
        )
        let v1 = store.refresh()
        #expect(v1.source == .online)
        #expect(v1.serial == 2)
        #expect(v1.withdrawn.contains(badSHA))

        // 4. Replay of serial 1 is rejected; store falls back to cache with problem=check_failed
        payload.value = (tempBytes, tempSig)
        let v2 = store.refresh()
        #expect(v2.source == .cache)
        #expect(v2.problem == .checkFailed)
        #expect(v2.serial == 2)

        // 5. Same serial 2 with different bytes is rejected
        let s2Alt = makeChannel(serial: 2, version: "v0.5.3-alpha", modes: ["temporary"])
        let s2AltSig = try sign(s2Alt, with: mainKey)
        payload.value = (s2Alt, s2AltSig)
        let v3 = store.refresh()
        #expect(v3.source == .cache)
        #expect(v3.problem == .checkFailed)

        // 6. Newer contract gives contract_newer
        let newer = makeChannel(serial: 3, contract: 2)
        let newerSig = try sign(newer, with: mainKey)
        payload.value = (newer, newerSig)
        let v4 = store.refresh()
        #expect(v4.problem == .contractNewer)

        // 7. Serial 3 re-listing badSHA as recommended stays withdrawn (sticky set)
        let s3 = makeChannel(serial: 3, sha: badSHA)
        let s3Sig = try sign(s3, with: mainKey)
        payload.value = (s3, s3Sig)
        let v5 = store.refresh()
        #expect(v5.source == .online)
        #expect(v5.serial == 3)
        #expect(v5.forGoggles(device: "e3t_zv902", incremental: "38460").main == nil)
    }
}

@Suite("ZipArchive security and PackageStore")
struct ZipAndPackageStoreTests {
    @Test func rejectsHostileZips() {
        // Symlink (S_IFLNK = 0o120000)
        var sym = ZipBuilder()
        sym.add("pkg/analog_cli.py", data: Data("print(1)\n".utf8), extAttr: 0o120777 << 16)
        let symData = sym.build()
        #expect(throws: PackageError.self) {
            try ZipArchive.check(data: symData, size: Int64(symData.count), entryPath: "pkg/analog_cli.py")
        }

        // Local header filename mismatch
        var mismatch = ZipBuilder()
        mismatch.add("pkg/analog_cli.py", data: Data("ok".utf8), localNameOverride: "pkg/other.py")
        let misData = mismatch.build()
        #expect(throws: PackageError.self) {
            try ZipArchive.check(data: misData, size: Int64(misData.count), entryPath: "pkg/analog_cli.py")
        }

        // Info-ZIP Unicode extra field (0x7075)
        var unicodeExtra = ZipBuilder()
        unicodeExtra.add("pkg/analog_cli.py", data: Data("ok".utf8), extra: Data([0x75, 0x70, 0x00, 0x00]))
        let uData = unicodeExtra.build()
        #expect(throws: PackageError.self) {
            try ZipArchive.check(data: uData, size: Int64(uData.count), entryPath: "pkg/analog_cli.py")
        }

        // Case-insensitive Windows collision
        var collide = ZipBuilder()
        collide.add("pkg/analog_cli.py", data: Data("a".utf8))
        collide.add("PKG/Analog_CLI.py", data: Data("b".utf8))
        let colData = collide.build()
        #expect(throws: PackageError.self) {
            try ZipArchive.check(data: colData, size: Int64(colData.count), entryPath: "pkg/analog_cli.py")
        }

        // Encrypted member
        var enc = ZipBuilder()
        enc.add("pkg/analog_cli.py", data: Data("a".utf8), flags: 0x0801)
        let encData = enc.build()
        #expect(throws: PackageError.self) {
            try ZipArchive.check(data: encData, size: Int64(encData.count), entryPath: "pkg/analog_cli.py")
        }

        // Unpack bomb (> 10x zip size)
        var bomb = ZipBuilder()
        bomb.add("pkg/analog_cli.py", data: Data("a".utf8), uncompSizeOverride: 100_000)
        let bombData = bomb.build()
        #expect(throws: PackageError.self) {
            try ZipArchive.check(data: bombData, size: Int64(bombData.count), entryPath: "pkg/analog_cli.py")
        }
    }

    @Test func downloadUnpackVerifyTamperReunpackAndKeepInstalled() throws {
        let dir = try tempDir("pkg")
        defer { try? FileManager.default.removeItem(at: dir) }

        var zb = ZipBuilder()
        zb.add("pkg/", extAttr: 0o040755 << 16)
        zb.add("pkg/analog_cli.py", data: Data("#!/usr/bin/env python3\nprint('hi')\n".utf8), method: 8)
        let zipData = zb.build()
        let sha = sha256Hex(zipData)

        let cv = ChannelVersion(
            version: "v0.5.2-alpha", status: "recommended", modes: ["temporary", "permanent"],
            zipURL: "https://github.com/AndriiShramko/shramko-analog-fpv-link/releases/download/v0.5.2-alpha/pkg.zip",
            zipSize: Int64(zipData.count), zipSHA256: sha,
            entry: ChannelEntryRef(kind: "python", path: "pkg/analog_cli.py", protocol: "menu-cli/1"),
            headline: "h", statusText: "s", limits: [], use: [], reason: "", changes: [:],
            colour: true, notesURL: nil, minGGLVersion: "1.7.1", adbVersion: "37.0.3-16887417",
            writes: ["/vendor/tinkerglass/"], needsChannel: false
        )
        let offer = ChannelOffer(version: cv, key: "e3t_zv902/38460", needsNewerProgram: false,
                                 canDownload: true, protocolOK: true, whyNot: [], runnable: true,
                                 cards: ["temporary", "permanent"])

        let store = PackageStore(baseDirectory: dir) { _, _, _, onChunk in
            try onChunk(zipData)
        }
        let prepared = try store.prepare(offer)
        #expect(FileManager.default.fileExists(atPath: prepared.entry.path))
        #expect(try String(contentsOf: prepared.entry, encoding: .utf8).contains("print('hi')"))

        // Tamper with unpacked file -> verify fails, prepare re-unpacks cleanly from kept zip
        try Data("TAMPERED".utf8).write(to: prepared.entry)
        #expect(throws: PackageError.self) { try store.verify(sha: sha) }
        let healed = try store.prepare(offer)
        #expect(try String(contentsOf: healed.entry, encoding: .utf8).contains("print('hi')"))

        // Stray file in package folder -> verify fails
        let stray = prepared.folder.appendingPathComponent("json.py")
        try Data("evil".utf8).write(to: stray)
        #expect(throws: PackageError.self) { try store.verify(sha: sha) }
        try FileManager.default.removeItem(at: stray)
        try store.verify(sha: sha)

        // Mark installed -> cleanup never deletes it, and prepareInstalled works offline
        try store.markInstalled(offer, when: 1000)
        let removed = store.cleanup(keep: [])
        #expect(removed.isEmpty)
        let offline = try store.prepareInstalled(sha: sha)
        #expect(offline.sha256 == sha)
    }
}
