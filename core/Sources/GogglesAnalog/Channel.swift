// The analog channel: Ed25519 signature verification, strict schema validation, serial monotonicity,
// sticky withdrawals and ChannelView/ChannelStore (1.7.1 spec A0, T17-7 F2).
// Ported from gui/analog_channel.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

#if os(Windows)
import WinSDK
#elseif canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum AnalogChannelConstants {
    public static let repoURL = "https://github.com/freepicheep/shramko-analog-fpv-link"
    public static let channelURLs: [(host: String, url: String)] = [
        ("raw", "https://raw.githubusercontent.com/freepicheep/shramko-analog-fpv-link/channel/analog-channel.json"),
        ("jsdelivr", "https://cdn.jsdelivr.net/gh/freepicheep/shramko-analog-fpv-link@channel/analog-channel.json"),
    ]
    public static let sigPrefix = Data("shramko-analog-channel/1\n".utf8)
    public static let trustedKeys: [String: Data] = [
        "freepicheep-2026-12": Data(hex: "8fe005c1919c1d6f1418729ea6b0eca7f87f37b40b240dce12462aedccbc1948")!,
    ]
    /// Spec A0.1 / A8 q11: Keep (permanent) only under the main PC's key.
    public static let permanentSigners: Set<String> = ["freepicheep-2026-12"]
    public static let channelType = "shramko-analog-channel"
    public static let contract = 1
    public static let maxFile = 256 * 1024
    public static let sigLength = 64
    public static let maxSerialDigits = 10
    public static let fetchTimeoutSeconds = 20.0
    public static let installFreshSeconds = 24.0 * 3600.0
    public static let defaultDevice = "e3t_zv902"
    public static let zipURLPrefix = repoURL + "/releases/download/"
    public static let notesURLPrefix = repoURL + "/"
    public static let statuses: [String] = ["recommended", "test", "old", "withdrawn"]
    public static let modes: [String] = ["temporary", "permanent"]
    public static let maxZipSize: Int64 = 512 * 1024 * 1024
    public static let goggles3Models: Set<String> = ["goggles3", "djigoggles3", "g3", "e3tzv902", "zv902"]
}

public struct ChannelError: Error, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case size, signature, json, contractNewer = "contract_newer", field, serial
    }
    public let why: Kind
    public let detail: String

    public init(_ why: Kind, _ detail: String = "") {
        self.why = why
        self.detail = detail
    }
}

public struct ChannelEntryRef: Equatable, Sendable {
    public let kind: String
    public let path: String
    public let `protocol`: String

    public init(kind: String, path: String, protocol proto: String) {
        self.kind = kind
        self.path = path
        self.protocol = proto
    }
}

public struct ChannelVersion: Equatable, Sendable {
    public let version: String
    public let status: String
    public let modes: [String]
    public let zipURL: String
    public let zipSize: Int64
    public let zipSHA256: String
    public let entry: ChannelEntryRef
    public let headline: String
    public let statusText: String
    public let limits: [String]
    public let use: [String]
    public let reason: String
    public let changes: [String: [String]]
    public let colour: Bool?
    public let notesURL: String?
    public let minGGLVersion: String?
    public let adbVersion: String?
    public let writes: [String]
    public let needsChannel: Bool
}

public struct ChannelFirmware: Equatable, Sendable {
    public let key: String
    public let name: String
    public let device: String
    public let incremental: String
    public let versions: [ChannelVersion]
}

public struct ChannelModelEntry: Equatable, Sendable {
    public let product: String
    public let name: String
    public let needs: String
    public let firmwares: [String: ChannelFirmware]
}

public struct ValidatedChannel: Equatable, Sendable {
    public let contract: Int
    public let serial: Int64
    public let published: String
    public let questions: [String]
    public let firmwares: [String: ChannelFirmware]
    /// 1.8.1: top-level `models` entries for goggles other than Goggles 3 (e.g. N3 `e3t_zv300`, Goggles 2 `e3t_zv900`).
    public let models: [String: ChannelModelEntry]
    public let signer: String?
    public let withdrawn: [String]

    public init(
        contract: Int,
        serial: Int64,
        published: String,
        questions: [String],
        firmwares: [String: ChannelFirmware],
        models: [String: ChannelModelEntry] = [:],
        signer: String?,
        withdrawn: [String]
    ) {
        self.contract = contract
        self.serial = serial
        self.published = published
        self.questions = questions
        self.firmwares = firmwares
        self.models = models
        self.signer = signer
        self.withdrawn = withdrawn
    }
}

public struct ChannelOffer: Equatable, Sendable {
    public let version: ChannelVersion
    public let key: String
    public let needsNewerProgram: Bool
    public let canDownload: Bool
    public let protocolOK: Bool
    public let whyNot: [String]
    public let runnable: Bool
    public let cards: [String]
    public var startable: Bool { !cards.isEmpty }
}

public struct GogglesChannelInfo: Equatable, Sendable {
    public let known: Bool
    public let key: String
    public let fwName: String?
    public let fwList: [String]
    public let main: ChannelOffer?
    public let others: [ChannelOffer]
}

public struct InstalledWithdrawnInfo: Equatable, Sendable {
    public let reason: String
    public let remover: ChannelOffer?
    public let nextVersion: String?
}

public enum ChannelSource: String, Sendable {
    case online, cache, builtin
}

public enum ChannelProblem: String, Sendable {
    case offline, checkFailed = "check_failed", contractNewer = "contract_newer"
}

// MARK: - Verification (Checks 1-3)

public enum AnalogChannel {
    /// Check 1: the name of the trusted key whose Ed25519 signature `sig` verifies over `SIG_PREFIX + data`, else nil.
    public static func signerOf(data: Data, sig: Data, keys: [String: Data] = AnalogChannelConstants.trustedKeys) -> String? {
        guard sig.count == AnalogChannelConstants.sigLength else { return nil }
        var message = AnalogChannelConstants.sigPrefix
        message.append(data)
        for name in keys.keys.sorted() {
            guard let raw = keys[name], let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { continue }
            if pub.isValidSignature(sig, for: message) {
                return name
            }
        }
        return nil
    }

    public static func notesURLOK(_ url: String, prefix: String = AnalogChannelConstants.notesURLPrefix) -> Bool {
        guard url.count <= 300, url.hasPrefix(prefix) else { return false }
        let rest = String(url.dropFirst(prefix.count))
        return repoPathOK(rest, allowAnchor: true)
    }

    public static func zipURLOK(_ url: String, prefix: String = AnalogChannelConstants.zipURLPrefix) -> Bool {
        guard url.count <= 300, url.hasPrefix(prefix) else { return false }
        let rest = String(url.dropFirst(prefix.count))
        let parts = rest.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 2 && parts[1].hasSuffix(".zip") && repoPathOK(rest, allowAnchor: false)
    }

    private static func repoPathOK(_ rest: String, allowAnchor: Bool) -> Bool {
        let path: String
        let anchor: String
        if allowAnchor, let hash = rest.firstIndex(of: "#") {
            path = String(rest[..<hash])
            anchor = String(rest[rest.index(after: hash)...])
        } else {
            path = rest
            anchor = ""
        }
        if !anchor.isEmpty, anchor.wholeMatch(of: /[A-Za-z0-9._-]+/) == nil { return false }
        var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.last == "" { parts.removeLast() }
        return parts.allSatisfy { p in
            !p.isEmpty && p != "." && p != ".." && p.wholeMatch(of: /[A-Za-z0-9._-]+/) != nil
        }
    }

    /// T17-7: an entry without `model` is a Goggles 3 entry; one whose `model` names anything else is set aside.
    public static func modelIsGoggles3(_ entry: [String: JSONValue]) -> Bool {
        guard let value = entry["model"] else { return true }
        guard let text = value.stringValue else { return false }
        let normalized = text.lowercased().filter { !$0.isWhitespace && $0 != "_" && $0 != "-" }
        return AnalogChannelConstants.goggles3Models.contains(normalized)
    }

    /// Checks 1-3 on fetched bytes; serial monotonicity (check 4) is enforced by `ChannelStore`.
    public static func checkBytes(
        data: Data,
        sig: Data,
        keys: [String: Data] = AnalogChannelConstants.trustedKeys,
        permanentSigners: Set<String> = AnalogChannelConstants.permanentSigners,
        zipURLPrefix: String = AnalogChannelConstants.zipURLPrefix,
        notesURLPrefix: String = AnalogChannelConstants.notesURLPrefix
    ) throws(ChannelError) -> ValidatedChannel {
        guard !data.isEmpty, data.count <= AnalogChannelConstants.maxFile else {
            throw ChannelError(.size)
        }
        guard let signer = signerOf(data: data, sig: sig, keys: keys) else {
            throw ChannelError(.signature)
        }
        let doc: JSONValue
        do {
            doc = try StrictJSON.parse(data, asciiOnly: true)
        } catch {
            throw ChannelError(.json, "\(error)")
        }
        return try validate(
            doc: doc, signer: signer,
            permanentSigners: permanentSigners,
            zipURLPrefix: zipURLPrefix,
            notesURLPrefix: notesURLPrefix
        )
    }

    private static func parseText(_ value: JSONValue?, cap: Int, where place: String) throws(ChannelError) -> String {
        guard let s = value?.stringValue, s.count <= cap else {
            throw ChannelError(.field, "\(place): text of at most \(cap) characters")
        }
        if s.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) {
            throw ChannelError(.field, "\(place): control character")
        }
        return s
    }

    private static func parseLines(_ value: JSONValue?, maxCount: Int, cap: Int, where place: String) throws(ChannelError) -> [String] {
        guard let arr = value?.arrayValue, arr.count <= maxCount else {
            throw ChannelError(.field, "\(place): at most \(maxCount) lines")
        }
        var out: [String] = []
        out.reserveCapacity(arr.count)
        for item in arr {
            out.append(try parseText(item, cap: cap, where: place))
        }
        return out
    }

    /// Check 3: validates and normalises a parsed channel JSON document. `signer == nil` is only for the built-in copy.
    public static func validate(
        doc: JSONValue,
        signer: String?,
        permanentSigners: Set<String> = AnalogChannelConstants.permanentSigners,
        zipURLPrefix: String = AnalogChannelConstants.zipURLPrefix,
        notesURLPrefix: String = AnalogChannelConstants.notesURLPrefix
    ) throws(ChannelError) -> ValidatedChannel {
        func need(_ cond: Bool, _ detail: String) throws(ChannelError) {
            if !cond { throw ChannelError(.field, detail) }
        }

        guard let obj = doc.objectValue, obj["type"]?.stringValue == AnalogChannelConstants.channelType else {
            throw ChannelError(.field, "type is not \(AnalogChannelConstants.channelType)")
        }
        guard let contract = obj["contract"]?.intValue, contract >= 1 else {
            throw ChannelError(.field, "contract")
        }
        if contract > AnalogChannelConstants.contract {
            throw ChannelError(.contractNewer, "contract \(contract)")
        }
        guard let serial = obj["serial"]?.intValue, serial >= 1,
              String(serial).count <= AnalogChannelConstants.maxSerialDigits else {
            throw ChannelError(.serial, "not a whole number of at most \(AnalogChannelConstants.maxSerialDigits) digits")
        }
        let published = try parseText(obj["published"] ?? .string(""), cap: 40, where: "published")
        let questions = try parseLines(obj["questions"] ?? .array([]), maxCount: 3, cap: 300, where: "questions")
        guard let fws = obj["firmwares"]?.arrayValue, fws.count <= 20 else {
            throw ChannelError(.field, "firmwares")
        }

        // F2: signer rule and withdrawals inspect EVERY entry of EVERY model (including top-level `models`) before filtering.
        var rawVersions: [[String: JSONValue]] = []
        for fw in fws {
            if let fwObj = fw.objectValue, let vs = fwObj["versions"]?.arrayValue {
                for v in vs {
                    if let vObj = v.objectValue { rawVersions.append(vObj) }
                }
            }
        }
        if let ms = obj["models"]?.arrayValue {
            for m in ms {
                if let mFws = m.objectValue?["firmwares"]?.arrayValue {
                    for fw in mFws {
                        if let vs = fw.objectValue?["versions"]?.arrayValue {
                            for v in vs {
                                if let vObj = v.objectValue { rawVersions.append(vObj) }
                            }
                        }
                    }
                }
            }
        }
        if let signer, !permanentSigners.contains(signer),
           rawVersions.contains(where: claimsPermanent) {
            throw ChannelError(.signature, "a permanent version signed by \(signer), not by the main PC")
        }
        let withdrawn = Set(rawVersions.compactMap(withdrawnSHA)).sorted()

        var firmwares: [String: ChannelFirmware] = [:]
        for (i, fwVal) in fws.enumerated() {
            let whereFw = "firmwares[\(i)]"
            guard let fw = fwVal.objectValue else { throw ChannelError(.field, whereFw) }
            if !modelIsGoggles3(fw) { continue }
            let name = try parseText(fw["name"], cap: 40, where: "\(whereFw).name")
            guard let inc = fw["incremental"]?.stringValue, inc.wholeMatch(of: /[0-9]{1,12}/) != nil else {
                throw ChannelError(.field, "\(whereFw).incremental")
            }
            let deviceVal = fw["device"] ?? .string(AnalogChannelConstants.defaultDevice)
            guard let device = deviceVal.stringValue, device.wholeMatch(of: /[a-z0-9_]{1,40}/) != nil else {
                throw ChannelError(.field, "\(whereFw).device")
            }
            let key = "\(device)/\(inc)"
            try need(firmwares[key] == nil, "\(whereFw): \(key) listed twice")
            guard let vs = fw["versions"]?.arrayValue, vs.count <= 30 else {
                throw ChannelError(.field, "\(whereFw).versions")
            }
            var parsedVersions: [ChannelVersion] = []
            for (j, vVal) in vs.enumerated() {
                if let vObj = vVal.objectValue, !modelIsGoggles3(vObj) { continue }
                parsedVersions.append(try parseVersion(vVal, where: "\(whereFw).versions[\(j)]", zipURLPrefix: zipURLPrefix, notesURLPrefix: notesURLPrefix))
            }
            firmwares[key] = ChannelFirmware(key: key, name: name, device: device, incremental: inc, versions: parsedVersions)
        }

        let models = parseOtherModels(obj, zipURLPrefix: zipURLPrefix, notesURLPrefix: notesURLPrefix)

        return ValidatedChannel(
            contract: Int(contract),
            serial: serial,
            published: published,
            questions: questions,
            firmwares: firmwares,
            models: models,
            signer: signer,
            withdrawn: withdrawn
        )
    }

    /// 1.8.1: reads top-level `models` for non-Goggles-3 goggles (N3 / Goggles 2).
    /// Any invalid entry, duplicate product, `e3t_zv902`, or entry listing a denied write path is set aside cleanly.
    private static func parseOtherModels(_ obj: [String: JSONValue], zipURLPrefix: String, notesURLPrefix: String) -> [String: ChannelModelEntry] {
        guard let ms = obj["models"]?.arrayValue, ms.count <= 20 else { return [:] }
        let rawProducts: [String] = ms.compactMap {
            $0.objectValue?["product"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        var out: [String: ChannelModelEntry] = [:]
        for (i, mVal) in ms.enumerated() {
            guard let m = mVal.objectValue,
                  let product = m["product"]?.stringValue,
                  product.wholeMatch(of: /[a-z0-9_]{1,40}/) != nil,
                  product != AnalogChannelConstants.defaultDevice,
                  rawProducts.filter({ $0 == product.lowercased() }).count == 1 else { continue }
            guard let modelWrites = try? parseLines(m["writes"] ?? .array([]), maxCount: 20, cap: 200, where: "models[\(i)].writes"),
                  !modelWrites.contains(where: WritePolicy.neverWrittenForModel),
                  let name = try? parseText(m["name"], cap: 40, where: "models[\(i)].name"),
                  let needs = try? parseText(m["needs"] ?? .string(""), cap: 40, where: "models[\(i)].needs"),
                  let fws = m["firmwares"]?.arrayValue, fws.count <= 20 else { continue }

            var parsedFws: [String: ChannelFirmware] = [:]
            var ok = true
            for (fi, fwVal) in fws.enumerated() {
                guard let fw = fwVal.objectValue,
                      let inc = fw["incremental"]?.stringValue,
                      inc.wholeMatch(of: /[0-9]{1,12}/) != nil,
                      parsedFws[inc] == nil,
                      let fwName = try? parseText(fw["name"], cap: 40, where: "models[\(i)].firmwares[\(fi)].name"),
                      let vs = fw["versions"]?.arrayValue, vs.count <= 30 else {
                    ok = false; break
                }
                var parsedVersions: [ChannelVersion] = []
                for (vi, vVal) in vs.enumerated() {
                    guard var vObj = vVal.objectValue, let rawStatus = vObj["status"]?.stringValue,
                          (AnalogChannelConstants.statuses.contains(rawStatus) || rawStatus == "experimental") else {
                        ok = false; break
                    }
                    if rawStatus == "experimental" { vObj["status"] = .string("test") }
                    if vObj["writes"] == nil { vObj["writes"] = .array(modelWrites.map(JSONValue.string)) }
                    guard let parsed = try? parseVersion(.object(vObj), where: "models[\(i)].firmwares[\(fi)].versions[\(vi)]", zipURLPrefix: zipURLPrefix, notesURLPrefix: notesURLPrefix),
                          !parsed.writes.contains(where: WritePolicy.neverWrittenForModel) else {
                        ok = false; break
                    }
                    parsedVersions.append(parsed)
                }
                if !ok { break }
                parsedFws[inc] = ChannelFirmware(key: "\(product)/\(inc)", name: fwName, device: product, incremental: inc, versions: parsedVersions)
            }
            if ok {
                out[product] = ChannelModelEntry(product: product, name: name, needs: needs, firmwares: parsedFws)
            }
        }
        return out
    }

    private static func claimsPermanent(_ v: [String: JSONValue]) -> Bool {
        guard v["status"]?.stringValue != "withdrawn" else { return false }
        if v["modes"]?.stringValue == "permanent" { return true }
        if let arr = v["modes"]?.arrayValue {
            return arr.contains { $0.stringValue == "permanent" }
        }
        return false
    }

    private static func withdrawnSHA(_ v: [String: JSONValue]) -> String? {
        guard v["status"]?.stringValue == "withdrawn", let raw = v["zip_sha256"]?.stringValue else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return s.wholeMatch(of: /[0-9a-f]{64}/) != nil ? s : nil
    }

    private static func parseVersion(_ value: JSONValue, where place: String, zipURLPrefix: String, notesURLPrefix: String) throws(ChannelError) -> ChannelVersion {
        guard let v = value.objectValue else { throw ChannelError(.field, "\(place): not an object") }
        let version = try parseText(v["version"], cap: 40, where: "\(place).version")
        guard !version.isEmpty else { throw ChannelError(.field, "\(place).version empty") }
        guard let status = v["status"]?.stringValue, AnalogChannelConstants.statuses.contains(status) else {
            throw ChannelError(.field, "\(place).status")
        }
        guard let modesRaw = v["modes"]?.arrayValue, !modesRaw.isEmpty else {
            throw ChannelError(.field, "\(place).modes")
        }
        let modeStrings = modesRaw.compactMap(\.stringValue)
        guard modeStrings.count == modesRaw.count,
              modeStrings.allSatisfy({ AnalogChannelConstants.modes.contains($0) }),
              Set(modeStrings).count == modeStrings.count else {
            throw ChannelError(.field, "\(place).modes")
        }
        let modes = AnalogChannelConstants.modes.filter { modeStrings.contains($0) }
        guard let zipURL = v["zip_url"]?.stringValue, zipURLOK(zipURL, prefix: zipURLPrefix) else {
            throw ChannelError(.field, "\(place).zip_url outside the analog releases")
        }
        guard let zipSize = v["zip_size"]?.intValue, zipSize > 0, zipSize <= AnalogChannelConstants.maxZipSize else {
            throw ChannelError(.field, "\(place).zip_size")
        }
        guard let zipSHA = v["zip_sha256"]?.stringValue, zipSHA.wholeMatch(of: /[0-9a-f]{64}/) != nil else {
            throw ChannelError(.field, "\(place).zip_sha256")
        }
        guard let entryObj = v["entry"]?.objectValue else {
            throw ChannelError(.field, "\(place).entry")
        }
        let entry = ChannelEntryRef(
            kind: try parseText(entryObj["kind"], cap: 20, where: "\(place).entry.kind"),
            path: try parseText(entryObj["path"], cap: 200, where: "\(place).entry.path"),
            protocol: try parseText(entryObj["protocol"], cap: 40, where: "\(place).entry.protocol")
        )
        let headline = try parseText(v["headline"] ?? .string(""), cap: 120, where: "\(place).headline")
        let statusText = try parseText(v["status_text"] ?? .string(""), cap: 300, where: "\(place).status_text")
        let limits = try parseLines(v["limits"] ?? .array([]), maxCount: 6, cap: 200, where: "\(place).limits")
        let use = try parseLines(v["use"] ?? .array([]), maxCount: 8, cap: 200, where: "\(place).use")
        let reason = try parseText(v["reason"] ?? .string(""), cap: 300, where: "\(place).reason")

        var changes: [String: [String]] = [:]
        if let chVal = v["changes"] {
            guard let chObj = chVal.objectValue,
                  chObj.keys.allSatisfy({ AnalogChannelConstants.modes.contains($0) }) else {
                throw ChannelError(.field, "\(place).changes")
            }
            for (k, val) in chObj {
                changes[k] = try parseLines(val, maxCount: 6, cap: 200, where: "\(place).changes.\(k)")
            }
        }
        var colour: Bool?
        if let colVal = v["colour"] {
            guard let b = colVal.boolValue else { throw ChannelError(.field, "\(place).colour") }
            colour = b
        }
        var notesURL: String?
        if let nVal = v["notes_url"] {
            guard let s = nVal.stringValue, notesURLOK(s, prefix: notesURLPrefix) else {
                throw ChannelError(.field, "\(place).notes_url outside the analog repository")
            }
            notesURL = s
        }
        var minGGL: String?
        if let mVal = v["min_ggl_version"] {
            guard let s = mVal.stringValue, s.wholeMatch(of: /[0-9]{1,4}(\.[0-9]{1,4}){0,3}/) != nil else {
                throw ChannelError(.field, "\(place).min_ggl_version")
            }
            minGGL = s
        }
        var adbVersion: String?
        if let aVal = v["adb_version"] {
            adbVersion = try parseText(aVal, cap: 40, where: "\(place).adb_version")
        }
        var writes: [String] = []
        if let wVal = v["writes"] {
            writes = try parseLines(wVal, maxCount: 20, cap: 200, where: "\(place).writes")
        }
        var needsChannel = false
        if let ncVal = v["needs_channel"] {
            guard let b = ncVal.boolValue else { throw ChannelError(.field, "\(place).needs_channel") }
            needsChannel = b
        }
        return ChannelVersion(
            version: version, status: status, modes: modes, zipURL: zipURL, zipSize: zipSize, zipSHA256: zipSHA,
            entry: entry, headline: headline, statusText: statusText, limits: limits, use: use, reason: reason,
            changes: changes, colour: colour, notesURL: notesURL, minGGLVersion: minGGL, adbVersion: adbVersion,
            writes: writes, needsChannel: needsChannel
        )
    }
}

// MARK: - ChannelView

public struct ChannelView: Sendable {
    public let source: ChannelSource?
    public let channel: ValidatedChannel?
    public let problem: ChannelProblem?
    public let validatedAt: Double
    public let now: Double
    public let withdrawn: Set<String>
    public let gglVersion: String?
    public var adbVersion: String?

    public init(
        source: ChannelSource?,
        channel: ValidatedChannel?,
        problem: ChannelProblem? = nil,
        validatedAt: Double = 0,
        now: Double = 0,
        withdrawn: Set<String> = [],
        gglVersion: String? = nil,
        adbVersion: String? = nil
    ) {
        self.source = source
        self.channel = channel
        self.problem = problem
        self.validatedAt = validatedAt
        self.now = now
        self.withdrawn = withdrawn.union(channel?.withdrawn ?? [])
        self.gglVersion = gglVersion
        self.adbVersion = adbVersion
    }

    public var serial: Int64? { channel?.serial }
    public var downloadsAllowed: Bool { source == .online || source == .cache }
    public var installAllowed: Bool {
        downloadsAllowed && validatedAt > 0 && now >= validatedAt && (now - validatedAt) <= AnalogChannelConstants.installFreshSeconds
    }

    /// UTC day of the last online validation, for "Using the list from {date}".
    public var date: String {
        guard validatedAt > 0 else { return "" }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date(timeIntervalSince1970: validatedAt))
    }

    public func knownFirmwareNames(device: String = AnalogChannelConstants.defaultDevice) -> [String] {
        guard let fws = channel?.firmwares.values else { return [] }
        return fws
            .filter { $0.device == device }
            .sorted { (Int64($0.incremental) ?? 0) > (Int64($1.incremental) ?? 0) }
            .map(\.name)
    }

    private func isWithdrawn(_ v: ChannelVersion) -> Bool {
        v.status == "withdrawn" || withdrawn.contains(v.zipSHA256)
    }

    private static func versionTuple(_ v: String?) -> [Int] {
        guard let v, v.wholeMatch(of: /[0-9]{1,4}(\.[0-9]{1,4}){0,3}/) != nil else { return [0] }
        return v.split(separator: ".").compactMap { Int($0) }
    }

    private static func versionGreater(_ lhs: [Int], _ rhs: [Int]) -> Bool {
        let count = max(lhs.count, rhs.count)
        for i in 0..<count {
            let a = i < lhs.count ? lhs[i] : 0
            let b = i < rhs.count ? rhs[i] : 0
            if a != b { return a > b }
        }
        return false
    }

    private func offer(_ v: ChannelVersion, main: Bool, key: String) -> ChannelOffer {
        let protocolOK = WritePolicy.runnableKinds.contains(v.entry.kind) && v.entry.protocol == WritePolicy.runnableProtocol
        let current = gglVersion ?? "0"
        let needsNewer = Self.versionGreater(Self.versionTuple(v.minGGLVersion), Self.versionTuple(current))
        let canDownload = downloadsAllowed && !needsNewer
        var why = WritePolicy.startProblems(
            version: v.version, zipSHA256: v.zipSHA256,
            entryKind: v.entry.kind, entryPath: v.entry.path, entryProtocol: v.entry.protocol,
            adbVersion: adbVersion, entryADBVersion: v.adbVersion,
            writes: v.writes, needsChannel: v.needsChannel
        )
        if !canDownload {
            why.append(needsNewer ? "program" : "download")
        }
        let runnable = why.isEmpty
        var cards: [String]
        if main {
            cards = v.modes
        } else if v.status == "test" {
            cards = v.modes == ["temporary"] ? ["temporary"] : []
        } else {
            cards = v.modes.contains("temporary") ? ["temporary"] : []
        }
        if !WritePolicy.permanentKeys.contains(key) || !installAllowed {
            cards = cards.filter { $0 != "permanent" }
        }
        if !runnable { cards = [] }
        return ChannelOffer(
            version: v, key: key, needsNewerProgram: needsNewer, canDownload: canDownload,
            protocolOK: protocolOK, whyNot: why, runnable: runnable, cards: cards
        )
    }

    public func forGoggles(device: String, incremental: String) -> GogglesChannelInfo {
        let key = "\(device)/\(incremental)"
        guard let fw = channel?.firmwares[key] else {
            return GogglesChannelInfo(known: false, key: key, fwName: nil, fwList: knownFirmwareNames(device: device),
                                      main: nil, others: [])
        }
        let live = fw.versions.filter { !isWithdrawn($0) }
        let main = live.first { $0.status == "recommended" }
        let others = live.filter { v in
            if let main, v == main { return false }
            return v.status == "test" || v.status == "old"
        }
        return GogglesChannelInfo(
            known: true, key: key, fwName: fw.name, fwList: [],
            main: main.map { offer($0, main: true, key: key) },
            others: others.map { offer($0, main: false, key: key) }
        )
    }

    public func maintenanceEntry(device: String, incremental: String) -> ChannelOffer? {
        let g = forGoggles(device: device, incremental: incremental)
        guard g.known, let main = g.main, main.runnable else { return nil }
        return main
    }

    public func installedWithdrawn(device: String, incremental: String, installedSHA256: String) -> InstalledWithdrawnInfo? {
        let key = "\(device)/\(incremental)"
        let mine = channel?.firmwares[key]?.versions.first { $0.zipSHA256 == installedSHA256 }
        guard withdrawn.contains(installedSHA256) || mine?.status == "withdrawn" else { return nil }
        let main = forGoggles(device: device, incremental: incremental).main
        return InstalledWithdrawnInfo(
            reason: mine?.reason ?? "",
            remover: maintenanceEntry(device: device, incremental: incremental),
            nextVersion: main?.version.version
        )
    }
}

// MARK: - ChannelStore

public final class ChannelStore: @unchecked Sendable {
    public typealias Fetch = @Sendable (_ url: String, _ timeout: Double) throws -> Data

    public let directory: URL
    public let keys: [String: Data]
    private let fetch: Fetch
    private let clock: @Sendable () -> Double
    private let builtinPath: URL?
    private let gglVersion: String?
    public var adbVersion: String?
    public private(set) var errors: [(host: String, why: String)] = []

    public static func defaultDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        defaultAnalogBase(environment: environment).appendingPathComponent("channel")
    }

    public init(
        baseDirectory: URL? = nil,
        keys: [String: Data] = AnalogChannelConstants.trustedKeys,
        fetch: Fetch? = nil,
        clock: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 },
        builtinPath: URL? = nil,
        gglVersion: String? = nil,
        adbVersion: String? = nil
    ) {
        self.directory = baseDirectory ?? Self.defaultDirectory()
        self.keys = keys
        self.fetch = fetch ?? Self.defaultFetch
        self.clock = clock
        self.builtinPath = builtinPath
        self.gglVersion = gglVersion
        self.adbVersion = adbVersion
    }

    private var jsonURL: URL { directory.appendingPathComponent("analog-channel.json") }
    private var sigURL: URL { directory.appendingPathComponent("analog-channel.json.sig") }
    private var stateURL: URL { directory.appendingPathComponent("channel-state.json") }
    private var withdrawnURL: URL { directory.appendingPathComponent("withdrawn.json") }

    public func state() -> [String: JSONValue] {
        guard let data = try? Data(contentsOf: stateURL),
              let doc = try? StrictJSON.parse(data, asciiOnly: false),
              let obj = doc.objectValue else { return [:] }
        return obj
    }

    public func withdrawn() -> Set<String> {
        guard let data = try? Data(contentsOf: withdrawnURL),
              let doc = try? StrictJSON.parse(data, asciiOnly: false),
              let arr = doc["sha256"]?.arrayValue else { return [] }
        return Set(arr.compactMap(\.stringValue).filter { $0.wholeMatch(of: /[0-9a-f]{64}/) != nil })
    }

    private func builtin() -> (channel: ValidatedChannel, sha256: String)? {
        guard let builtinPath, let data = try? Data(contentsOf: builtinPath),
              let doc = try? StrictJSON.parse(data, asciiOnly: true),
              let channel = try? AnalogChannel.validate(doc: doc, signer: nil) else { return nil }
        return (channel, sha256Hex(data))
    }

    private func serialSeen() -> (serial: Int64, sha256: String?) {
        let st = state()
        let own: (Int64, String?) = if let s = st["serial"]?.intValue, st["contract"]?.intValue == Int64(AnalogChannelConstants.contract) {
            (s, st["sha256"]?.stringValue)
        } else {
            (0, nil)
        }
        let floor: (Int64, String?) = if let b = builtin() {
            (b.channel.serial, b.sha256)
        } else {
            (0, nil)
        }
        return own.0 >= floor.0 ? own : floor
    }

    public func storedSerial() -> Int64 { serialSeen().serial }

    private func view(source: ChannelSource?, channel: ValidatedChannel?, problem: ChannelProblem?, validatedAt: Double = 0) -> ChannelView {
        ChannelView(
            source: source, channel: channel, problem: problem,
            validatedAt: validatedAt, now: clock(), withdrawn: withdrawn(),
            gglVersion: gglVersion, adbVersion: adbVersion
        )
    }

    private func fetchBounded(_ url: String) throws -> Data {
        let data = try fetch(url, AnalogChannelConstants.fetchTimeoutSeconds)
        if data.count > AnalogChannelConstants.maxFile {
            throw ChannelError(.size)
        }
        return data
    }

    public func refresh() -> ChannelView {
        errors = []
        var kinds: [ChannelProblem] = []
        for (host, url) in AnalogChannelConstants.channelURLs {
            let data: Data
            let sig: Data
            do {
                data = try fetchBounded(url)
                sig = try fetchBounded(url + ".sig")
            } catch let e as ChannelError {
                errors.append((host, e.why.rawValue))
                kinds.append(.checkFailed)
                continue
            } catch {
                errors.append((host, "network: \(type(of: error))"))
                kinds.append(.offline)
                continue
            }
            do {
                let channel = try accept(data: data, sig: sig)
                let validatedAt = state()["validated_at"]?.doubleValue ?? 0
                return view(source: .online, channel: channel, problem: nil, validatedAt: validatedAt)
            } catch let e {
                errors.append((host, e.why.rawValue))
                kinds.append(e.why == .contractNewer ? .contractNewer : .checkFailed)
                continue
            }
        }
        let problem: ChannelProblem = kinds.contains(.contractNewer) ? .contractNewer
            : (kinds.contains(.checkFailed) ? .checkFailed : .offline)
        return cached(problem: problem)
    }

    func accept(data: Data, sig: Data) throws(ChannelError) -> ValidatedChannel {
        let channel = try AnalogChannel.checkBytes(data: data, sig: sig, keys: keys)
        let sha = sha256Hex(data)
        let (stored, storedSHA) = serialSeen()
        if channel.serial < stored {
            throw ChannelError(.serial, "serial \(channel.serial) is lower than \(stored) seen before")
        }
        if channel.serial == stored && storedSHA != sha {
            throw ChannelError(.serial, "serial \(stored) was seen before with other bytes")
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let gone = Set(channel.withdrawn)
            let existing = withdrawn()
            if !gone.isSubset(of: existing) {
                let merged = existing.union(gone).sorted().map(JSONValue.string)
                try writeAtomic(data: StrictJSON.encode(.object(["sha256": .array(merged)]), pretty: true, asciiOnly: true),
                                to: withdrawnURL)
            }
            try writeAtomic(data: data, to: jsonURL)
            try writeAtomic(data: sig, to: sigURL)
            let stDoc: JSONValue = .object([
                "serial": .int(channel.serial),
                "sha256": .string(sha),
                "validated_at": .double(clock()),
                "contract": .int(Int64(channel.contract)),
            ])
            try writeAtomic(data: StrictJSON.encode(stDoc, pretty: true, asciiOnly: true), to: stateURL)
        } catch {
            throw ChannelError(.field, "could not write channel cache: \(error)")
        }
        return channel
    }

    public func cached(problem: ChannelProblem? = nil) -> ChannelView {
        if let data = try? Data(contentsOf: jsonURL),
           let sig = try? Data(contentsOf: sigURL),
           let channel = try? AnalogChannel.checkBytes(data: data, sig: sig, keys: keys) {
            let st = state()
            let fresh = st["sha256"]?.stringValue == sha256Hex(data) ? (st["validated_at"]?.doubleValue ?? 0) : 0
            return view(source: .cache, channel: channel, problem: problem, validatedAt: fresh)
        }
        if let b = builtin() {
            return view(source: .builtin, channel: b.channel, problem: problem ?? .offline)
        }
        return view(source: nil, channel: nil, problem: problem ?? .offline)
    }

    private static func defaultFetch(_ urlString: String, timeout: Double) throws -> Data {
        try StreamingHTTP.fetch(url: urlString, timeout: timeout, maxBytes: Int64(AnalogChannelConstants.maxFile) + 1)
    }
}

// MARK: - Helpers shared inside GogglesAnalog

func defaultAnalogBase(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
    if let local = environment["LOCALAPPDATA"], !local.isEmpty {
        return URL(fileURLWithPath: local).appendingPathComponent("ShramkoGogglesLink/analog")
    }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("ShramkoGogglesLink/analog")
}

func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

func sha256File(_ url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while true {
        let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
        if chunk.isEmpty { break }
        hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}

func fsPath(_ url: URL) -> String {
    url.withUnsafeFileSystemRepresentation { $0.map { String(cString: $0) } ?? url.path }
}

func replaceFileAtomic(at target: URL, with temp: URL) throws {
    #if os(Windows)
    let ok = fsPath(temp).withCString(encodedAs: UTF16.self) { src in
        fsPath(target).withCString(encodedAs: UTF16.self) { dst in
            MoveFileExW(src, dst, DWORD(MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
        }
    }
    if !ok {
        throw CocoaError(.fileWriteUnknown)
    }
    #else
    let rc: Int32 = temp.withUnsafeFileSystemRepresentation { src in
        target.withUnsafeFileSystemRepresentation { dst in
            guard let src, let dst else { return -1 }
            return rename(src, dst)
        }
    }
    if rc != 0 {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    #endif
}

func writeAtomic(data: Data, to path: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    let tmp = path.deletingLastPathComponent().appendingPathComponent("\(path.lastPathComponent).\(UUID().uuidString.prefix(8)).tmp")
    let created = fm.createFile(atPath: tmp.path, contents: nil)
    guard created else { throw CocoaError(.fileWriteUnknown) }
    do {
        let handle = try FileHandle(forWritingTo: tmp)
        defer { try? handle.close() }
        try handle.write(contentsOf: data)
        try handle.synchronize()
    } catch {
        try? fm.removeItem(at: tmp)
        throw error
    }
    for attempt in 0..<40 {
        do {
            try replaceFileAtomic(at: path, with: tmp)
            return
        } catch {
            if attempt == 39 {
                try? fm.removeItem(at: tmp)
                throw error
            }
            Thread.sleep(forTimeInterval: 0.025)
        }
    }
}

extension Data {
    init?(hex: String) {
        let chars = Array(hex.utf8)
        guard chars.count % 2 == 0 else { return nil }
        var out = Data(capacity: chars.count / 2)
        for i in stride(from: 0, to: chars.count, by: 2) {
            guard let hi = Self.hexDigit(chars[i]), let lo = Self.hexDigit(chars[i + 1]) else { return nil }
            out.append((hi << 4) | lo)
        }
        self = out
    }

    private static func hexDigit(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: byte - 0x30
        case 0x41...0x46: byte - 0x41 + 10
        case 0x61...0x66: byte - 0x61 + 10
        default: nil
        }
    }
}
