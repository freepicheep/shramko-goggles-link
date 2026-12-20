// Compares GogglesAnalog against the Python golden recordings (tests/swift_core/golden_analog.py).
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import Testing
@testable import GogglesAnalog

private func goldenJSON(_ name: String) throws -> JSONValue {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Golden/\(name).json")
    return try StrictJSON.parse(Data(contentsOf: url), asciiOnly: false)
}

private var repoRoot: URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // GogglesAnalogTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // swift-core
        .deletingLastPathComponent() // repo root
}

private func reqBool(_ v: JSONValue?) throws -> Bool {
    try #require(v?.boolValue as Bool?)
}

@Suite("Analog channel and write policy, as the Python checks them")
struct ChannelGoldenTests {
    let doc: JSONValue
    init() throws { doc = try goldenJSON("channel") }

    @Test func writeAllowed() throws {
        let cases = try #require(doc["write_allowed"]?.arrayValue)
        #expect(cases.count >= 35)
        for pair in cases {
            let arr = try #require(pair.arrayValue)
            let path = try #require(arr[0].stringValue)
            let expected = try reqBool(arr[1])
            #expect(WritePolicy.writeAllowed(path) == expected, "path: \(path)")
        }
    }

    @Test func tmpFolderOK() throws {
        let cases = try #require(doc["tmp_folder_ok"]?.arrayValue)
        for pair in cases {
            let arr = try #require(pair.arrayValue)
            let obj = try #require(arr[0].objectValue)
            let expected = try reqBool(arr[1])
            let version = try #require(obj["version"]?.stringValue)
            let sha = try #require(obj["zip_sha256"]?.stringValue)
            let writes = (obj["writes"]?.arrayValue ?? []).compactMap(\.stringValue)
            #expect(WritePolicy.tmpFolderOK(version: version, zipSHA256: sha, writes: writes) == expected, "\(version)")
        }
    }

    @Test func wroteAsDeclared() throws {
        let cases = try #require(doc["wrote_as_declared"]?.arrayValue)
        for item in cases {
            let arr = try #require(item.arrayValue)
            let writes = (arr[0].arrayValue ?? []).compactMap(\.stringValue)
            let wrote: [String]? = arr[1] == .null ? nil : (arr[1].arrayValue ?? []).compactMap(\.stringValue)
            let expected = try reqBool(arr[2])
            #expect(WritePolicy.wroteAsDeclared(writes: writes, wrote: wrote) == expected)
        }
    }

    @Test func parseADBVersion() throws {
        let cases = try #require(doc["parse_adb_version"]?.arrayValue)
        for item in cases {
            let arr = try #require(item.arrayValue)
            let text = try #require(arr[0].stringValue)
            let expected = arr[1].stringValue
            #expect(WritePolicy.parseADBVersion(text) == expected, "\(text)")
        }
    }

    private static let upstreamRepo = "https://github.com/AndriiShramko/shramko-analog-fpv-link"
    private static let upstreamZipPrefix = upstreamRepo + "/releases/download/"
    private static let upstreamNotesPrefix = upstreamRepo + "/"
    private static let upstreamKeys: [String: Data] = [
        "mainpc-2026-12": Data(hex: "e0ccf3d058580853d959675e989da6e4b1081f663fe6afdb6ba32a33be1a3071")!,
        "laptop-2026-12": Data(hex: "a4e84f41879d8f2e76a616d1dd4efe615136be3a72c770658a84e0ff20b05400")!,
    ]
    private static let upstreamPermanentSigners: Set<String> = ["mainpc-2026-12"]

    @Test func urls() throws {
        let cases = try #require(doc["urls"]?.arrayValue)
        for item in cases {
            let arr = try #require(item.arrayValue)
            let url = try #require(arr[0].stringValue)
            let zipOK = try reqBool(arr[1])
            let notesOK = try reqBool(arr[2])
            #expect(AnalogChannel.zipURLOK(url, prefix: Self.upstreamZipPrefix) == zipOK, "zip: \(url)")
            #expect(AnalogChannel.notesURLOK(url, prefix: Self.upstreamNotesPrefix) == notesOK, "notes: \(url)")
        }
        // Also verify freepicheep Swift fork URLs against the default production prefixes
        #expect(AnalogChannel.zipURLOK("https://github.com/freepicheep/shramko-analog-fpv-link/releases/download/v0.6.1-alpha/analog-v0.6.1-alpha.zip"))
        #expect(AnalogChannel.notesURLOK("https://github.com/freepicheep/shramko-analog-fpv-link/releases/tag/v0.6.1-alpha"))
        #expect(!AnalogChannel.zipURLOK("https://github.com/AndriiShramko/shramko-analog-fpv-link/releases/download/v0.6.1-alpha/analog-v0.6.1-alpha.zip"))
    }

    @Test func memberProblem() throws {
        let cases = try #require(doc["member_problem"]?.arrayValue)
        #expect(cases.count >= 20)
        for item in cases {
            let arr = try #require(item.arrayValue)
            let name = try #require(arr[0].stringValue)
            let hasProblem = try reqBool(arr[1])
            #expect((ZipArchive.memberProblem(name) != nil) == hasProblem, "member: \(name)")
        }
    }

    @Test func modelIsGoggles3() throws {
        let cases = try #require(doc["model_is_goggles3"]?.arrayValue)
        for item in cases {
            let arr = try #require(item.arrayValue)
            let entry = try #require(arr[0].objectValue)
            let expected = try reqBool(arr[1])
            #expect(AnalogChannel.modelIsGoggles3(entry) == expected, "\(entry)")
        }
    }

    @Test func startProblems() throws {
        let cases = try #require(doc["start_problems"]?.arrayValue)
        for item in cases {
            let arr = try #require(item.arrayValue)
            let v = try #require(arr[0].objectValue)
            let adbVer = arr[1].stringValue
            let expected = (arr[2].arrayValue ?? []).compactMap(\.stringValue)
            let entry = try #require(v["entry"]?.objectValue)
            let actual = WritePolicy.startProblems(
                version: v["version"]?.stringValue ?? "",
                zipSHA256: v["zip_sha256"]?.stringValue ?? "",
                entryKind: entry["kind"]?.stringValue ?? "",
                entryPath: entry["path"]?.stringValue ?? "",
                entryProtocol: entry["protocol"]?.stringValue ?? "",
                adbVersion: adbVer,
                entryADBVersion: v["adb_version"]?.stringValue,
                writes: (v["writes"]?.arrayValue ?? []).compactMap(\.stringValue),
                needsChannel: v["needs_channel"]?.boolValue ?? false
            )
            #expect(actual == expected)
        }
    }

    @Test func builtinSignedChannelVerifiesWithForkKey() throws {
        let jurl = repoRoot.appendingPathComponent("assets/analog_channel_builtin.json")
        let surl = URL(fileURLWithPath: jurl.path + ".sig")
        let data = try Data(contentsOf: jurl)
        let sig = try Data(contentsOf: surl)
        let signer = AnalogChannel.signerOf(data: data, sig: sig)
        #expect(signer == "freepicheep-2026-12")
        let validated = try AnalogChannel.checkBytes(data: data, sig: sig)
        #expect(validated.serial >= 9)
        let view = ChannelView(source: .online, channel: validated, problem: nil,
                               validatedAt: 1766200000.0, now: 1766200100.0,
                               gglVersion: "1.8.1", adbVersion: "37.0.3-16887417")
        let g3 = view.forGoggles(device: "e3t_zv902", incremental: "38460")
        #expect(g3.known)
        #expect(g3.main?.version.version == "v0.6.1-alpha")
        #expect(g3.main?.version.entry.kind == "swift")
        #expect(g3.main?.runnable == true)
        #expect(g3.main?.cards == ["temporary", "permanent"])
    }

    @Test func signedChannelsMatchPython() throws {
        let channels = try #require(doc["channels"]?.arrayValue)
        #expect(channels.count == 3)
        for item in channels {
            let ch = try #require(item.objectValue)
            let rel = try #require(ch["rel"]?.stringValue)
            if rel == "assets/analog_channel_builtin.json" { continue }
            let jurl = repoRoot.appendingPathComponent(rel)
            let surl = URL(fileURLWithPath: jurl.path + ".sig")
            let data = try Data(contentsOf: jurl)
            let sig = try Data(contentsOf: surl)

            let signer = AnalogChannel.signerOf(data: data, sig: sig, keys: Self.upstreamKeys)
            #expect(signer == ch["signer"]?.stringValue, "\(rel)")
            let validated = try AnalogChannel.checkBytes(
                data: data, sig: sig,
                keys: Self.upstreamKeys,
                permanentSigners: Self.upstreamPermanentSigners,
                zipURLPrefix: Self.upstreamZipPrefix,
                notesURLPrefix: Self.upstreamNotesPrefix
            )
            #expect(validated.serial == ch["serial"]?.intValue)
            #expect(validated.published == ch["published"]?.stringValue)
            #expect(validated.withdrawn == (ch["withdrawn"]?.arrayValue ?? []).compactMap(\.stringValue))

            let view = ChannelView(source: .online, channel: validated, problem: nil,
                                   validatedAt: 1765650000.0, now: 1765650100.0,
                                   gglVersion: "1.7.1", adbVersion: "37.0.3-16887417")
            let oldView = ChannelView(source: .cache, channel: validated, problem: .offline,
                                      validatedAt: 1765650000.0,
                                      now: 1765650000.0 + AnalogChannelConstants.installFreshSeconds + 10,
                                      gglVersion: "1.7.1", adbVersion: "37.0.3-16887417")
            #expect(view.knownFirmwareNames() == (ch["known_names"]?.arrayValue ?? []).compactMap(\.stringValue))
            #expect(view.date == ch["date"]?.stringValue)

            let offers = try #require(ch["offers"]?.objectValue)
            for (inc, expVal) in offers {
                let exp = try #require(expVal.objectValue)
                let g = view.forGoggles(device: "e3t_zv902", incremental: inc)
                let gOld = oldView.forGoggles(device: "e3t_zv902", incremental: inc)
                let maint = view.maintenanceEntry(device: "e3t_zv902", incremental: inc)
                #expect(g.known == exp["known"]?.boolValue, "\(rel)/\(inc)")
                #expect(g.fwName == exp["fw_name"]?.stringValue, "\(rel)/\(inc)")
                #expect(g.main?.version.version == exp["main_version"]?.stringValue, "\(rel)/\(inc)")
                #expect(g.main?.cards == exp["main_cards"]?.arrayValue?.compactMap(\.stringValue), "\(rel)/\(inc)")
                #expect(g.main?.runnable == exp["main_runnable"]?.boolValue, "\(rel)/\(inc)")
                #expect(g.main?.whyNot == exp["main_why_not"]?.arrayValue?.compactMap(\.stringValue), "\(rel)/\(inc)")
                #expect(gOld.main?.cards == exp["main_cards_stale"]?.arrayValue?.compactMap(\.stringValue), "\(rel)/\(inc)")
                #expect(maint?.version.version == exp["maintenance"]?.stringValue, "\(rel)/\(inc)")
            }
        }
    }

    @Test func realZlibDeflatedZipChecksAndExtractsByteForByte() throws {
        let dz = try #require(doc["deflated_zip"]?.objectValue)
        let b64 = try #require(dz["b64"]?.stringValue)
        let zipData = try #require(Data(base64Encoded: b64))
        let size = try #require(dz["size"]?.intValue)
        #expect(Int64(zipData.count) == size)
        #expect(sha256Hex(zipData) == dz["sha256"]?.stringValue)

        let entries = try ZipArchive.check(data: zipData, size: size, entryPath: "pkg/analog_cli.py")
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { $0.compressionMethod == 8 })

        let entryObj = try #require(entries.first { $0.relativePath == "pkg/analog_cli.py" })
        let payloadObj = try #require(entries.first { $0.relativePath == "pkg/payload.bin" })
        let entryRaw = try ZipArchive.extract(entryObj, from: zipData)
        let payloadRaw = try ZipArchive.extract(payloadObj, from: zipData)

        #expect(sha256Hex(entryRaw) == dz["entry_sha256"]?.stringValue)
        #expect(sha256Hex(payloadRaw) == dz["payload_sha256"]?.stringValue)
        #expect(Int64(payloadRaw.count) == dz["payload_len"]?.intValue)
    }
}

@Suite("Coexist rules (tg_coexist.py), as the Python decides them")
struct CoexistGoldenTests {
    let doc: JSONValue
    init() throws { doc = try goldenJSON("coexist") }

    @Test func shellCommandsMatchExactly() {
        #expect(Coexist.tgStateCommand == doc["tg_state_cmd"]?.stringValue)
        #expect(Coexist.vendorRWCommand == doc["vendor_rw_cmd"]?.stringValue)
        #expect(Coexist.tgdStatusCommand == doc["tgd_status_cmd"]?.stringValue)
        #expect(Coexist.uiAfterCommand == doc["ui_after_cmd"]?.stringValue)
    }

    @Test func scenarios() throws {
        let wdSHA = try #require(doc["wd_sha"]?.stringValue)
        let scenarios = try #require(doc["scenarios"]?.arrayValue)
        #expect(scenarios.count >= 30)
        for item in scenarios {
            let s = try #require(item.objectValue)
            let name = try #require(s["name"]?.stringValue)
            let text = try #require(s["text"]?.stringValue)
            let ram = s["ram"]?.boolValue
            let st = Coexist.parseTGState(text)
            #expect(st.installed == s["installed"]?.boolValue, "\(name): installed")
            #expect(st.complete == s["complete"]?.boolValue, "\(name): complete")
            #expect(st.doubt == (s["doubt"]?.arrayValue ?? []).compactMap(\.stringValue), "\(name): doubt")
            #expect(st.sel == s["sel"]?.stringValue, "\(name): sel")
            #expect(st.bootmode == s["bootmode"]?.stringValue, "\(name): bootmode")
            #expect(st.live == s["live"]?.boolValue, "\(name): live")
            #expect(st.sessionOK == s["session_ok"]?.boolValue, "\(name): session_ok")
            #expect(st.stale == s["stale"]?.boolValue, "\(name): stale")
            #expect(st.t5c == s["t5c"]?.boolValue, "\(name): t5c")
            #expect(Coexist.analogState(st).rawValue == s["analog_state"]?.stringValue, "\(name): analog_state")
            #expect(Coexist.decide(st, wdSHA: wdSHA, ram: { ram }) == s["decision"]?.stringValue, "\(name): decision")
            #expect(Coexist.tgUIDoubt(st, oursSeen: false) == s["ui_doubt_no_ours"]?.stringValue, "\(name): ui_doubt_no_ours")
            #expect(Coexist.tgUIDoubt(st, oursSeen: true) == s["ui_doubt_ours"]?.stringValue, "\(name): ui_doubt_ours")
        }
    }

    @Test func statusRam() throws {
        let cases = try #require(doc["status_ram"]?.arrayValue)
        for item in cases {
            let arr = try #require(item.arrayValue)
            let text = try #require(arr[0].stringValue)
            let expected = arr[1].boolValue
            #expect(Coexist.statusRam(text) == expected, "\(text)")
        }
    }

    @Test func stopCommands() throws {
        let cases = try #require(doc["stop_cmds"]?.arrayValue)
        for item in cases {
            let obj = try #require(item.objectValue)
            let name = try #require(obj["name"]?.stringValue)
            let sesObj = try #require(obj["session"]?.objectValue)
            let session = sesObj.compactMapValues(\.stringValue)
            let bootID = try #require(obj["boot_id"]?.stringValue)
            #expect(Coexist.tgStopCommand(session: session, bootID: bootID) == obj["cmd"]?.stringValue, "\(name)")
        }
    }

    @Test func refusalsAndEndLines() throws {
        for item in try #require(doc["refusals"]?.arrayValue) {
            let obj = try #require(item.objectValue)
            let code = try #require(obj["code"]?.stringValue)
            let paused = try reqBool(obj["paused"])
            let changed = try reqBool(obj["changed"])
            let expected = try #require(obj["text"]?.stringValue)
            #expect(Coexist.refusal(code, paused: paused, changed: changed).text == expected, "\(code) \(paused) \(changed)")
        }
        for item in try #require(doc["end_lines"]?.arrayValue) {
            let obj = try #require(item.objectValue)
            let s = try #require(obj["session"]?.objectValue)
            let flags = CoexistSessionFlags(
                tgPaused: s["tg_paused"]?.boolValue ?? false,
                tgInstalled: s["tg_installed"]?.boolValue ?? false,
                selinuxWrote: s["selinux_wrote"]?.boolValue ?? false,
                radioNotBack: s["radio_not_back"]?.boolValue ?? false
            )
            let expected = (obj["lines"]?.arrayValue ?? []).compactMap(\.stringValue)
            #expect(Coexist.endLines(flags) == expected)
        }
    }
}

@Suite("Runner verdict and judgement, as the Python evaluates them")
struct RunnerGoldenTests {
    let doc: JSONValue
    init() throws { doc = try goldenJSON("runner") }

    @Test func serialAndFinal() throws {
        for item in try #require(doc["serial_ok"]?.arrayValue) {
            let arr = try #require(item.arrayValue)
            #expect(Verdict.serialOK(arr[0].stringValue ?? "") == arr[1].boolValue)
        }
        for item in try #require(doc["parse_final"]?.arrayValue) {
            let arr = try #require(item.arrayValue)
            #expect((Verdict.parseFinal(arr[0].stringValue) != nil) == arr[1].boolValue, "\(arr[0])")
        }
    }

    @Test func judgeAndStatusAgrees() throws {
        for item in try #require(doc["judge"]?.arrayValue) {
            let obj = try #require(item.objectValue)
            let verb = try #require(AnalogVerb(rawValue: obj["verb"]?.stringValue ?? ""))
            let rc = Int32(try #require(obj["rc"]?.intValue))
            let fin = obj["final"]?.objectValue
            let writes = obj["writes"]?.arrayValue?.compactMap(\.stringValue)
            let log = obj["log"]?.stringValue ?? ""
            let expected = try #require(obj["result"]?.arrayValue)
            let (out, code) = Verdict.judge(verb: verb, rc: rc, final: fin, writes: writes, logText: log)
            #expect(out.rawValue == expected[0].stringValue, "\(verb) rc=\(rc)")
            #expect(code == expected[1].stringValue, "\(verb) rc=\(rc)")
        }
        for item in try #require(doc["status_agrees"]?.arrayValue) {
            let obj = try #require(item.objectValue)
            let verb = try #require(AnalogVerb(rawValue: obj["verb"]?.stringValue ?? ""))
            let rc = Int32(try #require(obj["rc"]?.intValue))
            let fin = obj["final"]?.objectValue
            let log = obj["log"]?.stringValue ?? ""
            let expected = try reqBool(obj["agrees"])
            #expect(Verdict.statusAgrees(for: verb, rc: rc, final: fin, logText: log) == expected)
        }
    }
}

@Suite("Panel facts, gates, USB facts and A2 rows, as the Python computes them")
struct PanelGoldenTests {
    let doc: JSONValue
    init() throws { doc = try goldenJSON("panel") }

    @Test func busKeysAndKeepGate() throws {
        for item in try #require(doc["bus_keys"]?.arrayValue) {
            let arr = try #require(item.arrayValue)
            #expect(PanelFacts.busKey(arr[0].stringValue) == arr[1].stringValue)
        }
        for item in try #require(doc["keep_gate"]?.arrayValue) {
            let arr = try #require(item.arrayValue)
            let saved = arr[0].objectValue
            let bus = arr[1].stringValue
            let pauseOK = try reqBool(arr[2])
            let expected = arr[3].stringValue
            #expect(PanelFacts.keepGate(saved: saved, bus: bus, pauseOK: pauseOK)?.rawValue == expected)
        }
    }

    @Test func a2RowsAndExtras() throws {
        let rows = try #require(doc["rows"]?.arrayValue)
        #expect(rows.count >= 50)
        for item in rows {
            let obj = try #require(item.objectValue)
            let name = try #require(obj["name"]?.stringValue)
            let fObj = try #require(obj["facts"]?.objectValue)
            let out = try #require(obj["out"]?.objectValue)
            let facts = decodeRowFacts(fObj)
            let decision = RowChoice.chooseRow(facts)
            #expect(decision.row == out["row"]?.stringValue, "\(name): row")
            #expect(decision.primary == out["primary"]?.stringValue, "\(name): primary")
            #expect(decision.actions == (out["actions"]?.arrayValue ?? []).compactMap(\.stringValue), "\(name): actions")
            #expect(decision.banner == out["banner"]?.stringValue, "\(name): banner")
            #expect(decision.tryOnly == out["try_only"]?.boolValue, "\(name): try_only")
            if let expParams = out["params"]?.objectValue {
                #expect(decision.params == expParams, "\(name): params")
            }
        }
    }

    @Test func asksCheckAndRestoreMatrix() throws {
        for item in try #require(doc["asks_check"]?.arrayValue) {
            let arr = try #require(item.arrayValue)
            #expect(RowChoice.asksCheck(arr[0].stringValue) == arr[1].boolValue)
        }
        for item in try #require(doc["restore_matrix"]?.arrayValue) {
            let obj = try #require(item.objectValue)
            let r = try #require(obj["read"]?.objectValue)
            let verb = try #require(AnalogVerb(rawValue: obj["verb"]?.stringValue ?? ""))
            let ok = r["ok"]?.boolValue ?? false
            let st = r["state"]?.stringValue.flatMap(AnalogDeviceState.init(rawValue:))
            let ours = r["ours"]?.boolValue
            let foreign = r["foreign"]?.boolValue ?? false
            #expect(PanelFacts.restoreNeeded(verb: verb, state: st, ours: ours) == obj["restore_needed"]?.boolValue)
            #expect(PanelFacts.restoreNeededUnknown(verb: verb, ok: ok, state: st, ours: ours, foreign: foreign)
                    == obj["restore_needed_unknown"]?.boolValue)
            #expect(PanelFacts.meaningfulNow(verb: verb, state: st, ours: ours, held: false) == obj["meaningful_false"]?.boolValue)
            #expect(PanelFacts.meaningfulNow(verb: verb, state: st, ours: ours, held: true) == obj["meaningful_true"]?.boolValue)
        }
    }

    @Test func usbFactsFirmwareAndModelStatus() throws {
        for item in try #require(doc["usb_facts"]?.arrayValue) {
            let obj = try #require(item.objectValue)
            let name = try #require(obj["name"]?.stringValue)
            let chosen = obj["chosen"]?.stringValue
            let census: [AnalogUSBCensusEntry] = (obj["census"]?.arrayValue ?? []).compactMap { entry in
                guard let e = entry.objectValue else { return nil }
                return AnalogUSBCensusEntry(
                    key: e["key"]?.stringValue ?? "",
                    busName: e["bus_name"]?.stringValue ?? "",
                    code: e["code"]?.stringValue,
                    verdict: e["verdict"]?.stringValue ?? "unknown",
                    tinkerglass: e["tinkerglass"]?.boolValue ?? false,
                    g3: e["g3"]?.boolValue ?? false,
                    adb: e["adb"]?.boolValue ?? false,
                    asks: e["asks"]?.boolValue ?? false
                )
            }
            let expected = try #require(obj["out"]?.objectValue)
            let actual = AnalogUSB.usbFacts(census: census, chosen: chosen)
            #expect(actual.usb == expected["usb"]?.stringValue, "\(name): usb")
            #expect(actual.guardActive == (expected["guard"]?.boolValue ?? false), "\(name): guard")
            #expect(actual.bus == expected["bus"]?.stringValue, "\(name): bus")
            #expect(actual.adb == (expected["adb"]?.boolValue ?? false), "\(name): adb")
            #expect(actual.asks == (expected["asks"]?.boolValue ?? false), "\(name): asks")
            #expect(actual.chosen == expected["chosen"]?.stringValue, "\(name): chosen")
            #expect(actual.key == expected["key"]?.stringValue, "\(name): key")
        }
        for item in try #require(doc["firmware_in"]?.arrayValue) {
            let arr = try #require(item.arrayValue)
            #expect(AnalogUSB.firmwareIn(arr[0].stringValue ?? "") == arr[1].stringValue)
        }
        for item in try #require(doc["model_status"]?.arrayValue) {
            let arr = try #require(item.arrayValue)
            #expect(AnalogUSB.modelStatus(model: arr[0].stringValue ?? "", firmware: arr[1].stringValue) == arr[2].stringValue)
        }
    }

    private func decodeRowFacts(_ o: [String: JSONValue]) -> RowFacts {
        var f = RowFacts()
        f.usb = o["usb"]?.stringValue ?? "none"
        f.chosen = o["chosen"]?.stringValue
        f.model = o["model"]?.stringValue
        f.code = o["code"]?.stringValue
        f.key = o["key"]?.stringValue
        f.adb = o["adb"]?.boolValue ?? false
        f.asks = o["asks"]?.boolValue ?? false
        f.guardActive = o["guard"]?.boolValue ?? false
        f.journalLive = o["journal_live"]?.boolValue ?? false
        f.runner = o["runner"]?.stringValue
        f.channelPresent = o["channel_present"]?.boolValue ?? false
        f.channelProblem = o["channel_problem"]?.stringValue
        f.installAllowed = o["install_allowed"]?.boolValue ?? true
        f.pcScreen = o["pc_screen"]?.boolValue ?? false
        f.djiAssistant = o["dji_assistant"]?.boolValue ?? false
        f.lockHeld = o["lock_held"]?.boolValue ?? false
        f.notRestored = o["not_restored"]?.boolValue ?? false
        f.notRestoredOther = o["not_restored_other"]?.boolValue ?? false
        f.unfinished = o["unfinished"]?.stringValue
        f.removed = o["removed"]?.boolValue ?? false
        f.held = o["held"]?.boolValue ?? false
        f.sizeMB = o["size_mb"]?.doubleValue
        f.codes = (o["codes"]?.arrayValue ?? []).compactMap(\.stringValue)
        if let rObj = o["read"]?.objectValue {
            var r = PanelRead()
            r.ok = rObj["ok"]?.boolValue ?? false
            r.why = rObj["why"]?.stringValue
            r.detail = rObj["detail"]?.stringValue
            r.firmware = rObj["firmware"]?.stringValue
            r.usbKey = rObj["usb_key"]?.stringValue
            r.incremental = rObj["incremental"]?.stringValue
            r.state = rObj["state"]?.stringValue.flatMap(AnalogDeviceState.init(rawValue:))
            r.known = rObj["known"]?.boolValue ?? false
            r.fwName = rObj["fw_name"]?.stringValue
            r.fwList = (rObj["fw_list"]?.arrayValue ?? []).compactMap(\.stringValue)
            r.mainFW = rObj["main_fw"]?.boolValue ?? false
            r.usbAtPowerOn = rObj["usb_at_power_on"]?.boolValue ?? false
            r.needsPowerCycle = rObj["needs_power_cycle"]?.boolValue ?? false
            r.foreign = rObj["foreign"]?.boolValue ?? false
            r.ours = rObj["ours"]?.boolValue
            r.oursPkg = rObj["ours_pkg"]?.boolValue
            r.oursReason = rObj["ours_reason"]?.stringValue
            r.installedVersion = rObj["installed_version"]?.stringValue
            if let m = rObj["main"]?.objectValue {
                r.main = OfferCard(
                    version: m["version"]?.stringValue ?? "",
                    cards: (m["cards"]?.arrayValue ?? []).compactMap(\.stringValue)
                )
            }
            if let w = rObj["withdrawn"]?.objectValue {
                r.withdrawn = WithdrawnRowInfo(reason: w["reason"]?.stringValue, nextVersion: w["next_version"]?.stringValue)
            }
            if let n = rObj["newer"]?.objectValue, let v = n["version"]?.stringValue {
                r.newer = NewerVersionInfo(version: v, headline: n["headline"]?.stringValue)
            }
            f.read = r
        }
        return f
    }
}
