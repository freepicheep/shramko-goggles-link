import Foundation
import Testing

@testable import GogglesLinkCore

@Suite("Stream-Einstellungen")
struct StreamSettingsTests {
    @Test("Standard: nur der Bildschirm wird genannt, der Rest bleibt automatisch")
    func defaults() {
        let settings = StreamSettings()

        #expect(settings.senderArguments == ["--display", "0"])
        #expect(settings.backendArguments == ["run", "--source", "desktop", "--", "--display", "0"])
    }

    @Test("Testbild braucht keinen Bildschirm")
    func testPattern() {
        #expect(StreamSettings(source: .test).backendArguments == ["run", "--source", "test", "--"])
    }

    @Test("Alle gewählten Optionen erreichen den Sender")
    func allOptions() {
        let settings = StreamSettings(source: .desktop, displayIndex: 1, zoom: 1.5, frameRate: .fps100,
                                      preset: .latency, encoder: .x264, megabits: 25)

        #expect(settings.senderArguments == ["--display", "1", "--zoom", "1.50", "--fps", "100",
                                             "--preset", "latency", "--encoder", "libx264", "--mbit", "25"])
    }

    @Test("Werte außerhalb der Grenzen werden eingefangen")
    func clamps() {
        let settings = StreamSettings(displayIndex: -3, zoom: 99, megabits: 100_000)

        #expect(settings.displayIndex == 0)
        #expect(settings.zoom == StreamSettings.zoomRange.upperBound)
        #expect(settings.megabits == StreamSettings.bitrateRange.upperBound)
    }

    @Test("Der Zoom wird unabhängig von der Sprache des Macs mit Punkt geschrieben")
    func zoomUsesADecimalPoint() {
        #expect(StreamSettings(zoom: 2.25).senderArguments.contains("2.25"))
    }

    @Test("Speichern und Laden ergibt dieselben Einstellungen")
    func roundTrip() throws {
        let settings = StreamSettings(source: .test, displayIndex: 2, zoom: 2, frameRate: .fps50,
                                      preset: .quality, encoder: .videoToolbox, megabits: 30)

        let loaded = try JSONDecoder().decode(StreamSettings.self, from: JSONEncoder().encode(settings))

        #expect(loaded == settings)
    }

    @Test("Eine beschädigte oder manipulierte Datei ergibt sichere Werte")
    func tamperedFile() throws {
        let json = #"{"source":"webcam","displayIndex":-1,"zoom":500,"frameRate":75,"encoder":"; rm -rf /","megabits":"viel"}"#

        let loaded = try JSONDecoder().decode(StreamSettings.self, from: Data(json.utf8))

        #expect(loaded == StreamSettings(zoom: StreamSettings.zoomRange.upperBound))
    }

    @Test("Eine Änderung erzeugt einen neuen Wert")
    func copies() {
        let original = StreamSettings()

        let changed = original.with(zoom: 2).with(source: .test).with(frameRate: .fps50)

        #expect(original == StreamSettings())
        #expect(changed == StreamSettings(source: .test, zoom: 2, frameRate: .fps50))
    }
}

@Suite("Werkzeugsuche")
struct ToolchainTests {
    private func locator(existing: Set<String>, resources: String? = "/App/Resources") -> ToolLocator {
        ToolLocator(resources: resources, exists: { existing.contains($0) })
    }

    private let bundledParts: Set<String> = [
        "/App/Resources/backend/gl_backend.py",
        "/App/Resources/upstream/orchestrator/deploy_goggles3.py",
        "/App/Resources/pydeps/usb/core.py",
    ]

    @Test("Ohne alles fehlt alles")
    func nothingFound() {
        let toolchain = locator(existing: []).locate()

        #expect(toolchain.missing == Toolchain.Tool.allCases)
        #expect(toolchain.command(backendArguments: ["detect"], baseEnvironment: [:]) == nil)
    }

    @Test("Mitgelieferte Werkzeuge haben Vorrang vor Homebrew")
    func bundledWins() {
        let toolchain = locator(existing: bundledParts.union([
            "/App/Resources/bin/adb", "/opt/homebrew/bin/adb",
        ])).locate()

        #expect(toolchain.paths[.adb] == "/App/Resources/bin/adb")
    }

    @Test("Homebrew auf Apple Silicon und auf Intel wird gefunden")
    func homebrewPrefixes() {
        let toolchain = locator(existing: ["/opt/homebrew/bin/ffmpeg", "/usr/local/lib/libusb-1.0.dylib"]).locate()

        #expect(toolchain.paths[.ffmpeg] == "/opt/homebrew/bin/ffmpeg")
        #expect(toolchain.paths[.libusb] == "/usr/local/lib/libusb-1.0.dylib")
    }

    @Test("Ein leerer upstream-Ordner zählt nicht als vorhanden")
    func upstreamNeedsItsMarker() {
        let toolchain = locator(existing: ["/App/Resources/upstream"]).locate()

        #expect(toolchain.missing.contains(.upstream))
    }

    @Test("Vollständige Werkzeugkette ergibt den Startbefehl")
    func completeCommand() throws {
        let toolchain = locator(existing: bundledParts.union([
            "/opt/homebrew/bin/python3", "/opt/homebrew/bin/adb", "/opt/homebrew/bin/ffmpeg",
            "/opt/homebrew/lib/libusb-1.0.dylib",
        ])).locate()

        let command = try #require(toolchain.command(backendArguments: ["--watch-parent", "detect"],
                                                     baseEnvironment: ["HOME": "/Users/x"]))

        #expect(toolchain.isComplete)
        #expect(command.executable == "/opt/homebrew/bin/python3")
        #expect(command.arguments == ["-B", "-s", "-u", "/App/Resources/backend/gl_backend.py",
                                      "--watch-parent", "detect"])
        #expect(command.environment["SHRAMKO_ADB"] == "/opt/homebrew/bin/adb")
        #expect(command.environment["GL_LIBUSB"] == "/opt/homebrew/lib/libusb-1.0.dylib")
        #expect(command.environment["PATH"]?.hasPrefix("/opt/homebrew/bin:") == true)
    }

    @Test("Fremde Python-Variablen werden nicht an das Hilfsprogramm vererbt")
    func environmentIsNotInherited() throws {
        let toolchain = locator(existing: bundledParts.union([
            "/opt/homebrew/bin/python3", "/opt/homebrew/bin/adb", "/opt/homebrew/bin/ffmpeg",
            "/opt/homebrew/lib/libusb-1.0.dylib",
        ])).locate()

        let command = try #require(toolchain.command(
            backendArguments: [],
            baseEnvironment: ["PYTHONPATH": "/tmp/evil", "PYTHONSTARTUP": "/tmp/evil.py",
                              "DYLD_INSERT_LIBRARIES": "/tmp/evil.dylib"]))

        #expect(command.environment["PYTHONPATH"] == nil)
        #expect(command.environment["PYTHONSTARTUP"] == nil)
        #expect(command.environment["DYLD_INSERT_LIBRARIES"] == nil)
    }
}

@Suite("The engine in place of Python")
struct EngineToolchainTests {
    private let engine = "/App/Resources/../MacOS/gl-engine"
    private let files = "/App/Resources/upstream/goggles-mods/dist/SHA256SUMS.txt"

    private func toolchain(_ existing: Set<String>) -> Toolchain {
        ToolLocator(resources: "/App/Resources", exists: { existing.contains($0) }).locate()
    }

    @Test("It needs only adb and the files for the goggles")
    func needs() throws {
        #expect(toolchain([engine]).missing == [.upstream, .adb])
        #expect(toolchain([engine, files]).command(backendArguments: [], baseEnvironment: [:]) == nil)

        let complete = toolchain([engine, files, "/opt/homebrew/bin/adb"])
        let command = try #require(complete.command(
            backendArguments: ["--watch-parent", "detect"],
            baseEnvironment: ["HOME": "/Users/x", "TMPDIR": "/t", "DYLD_INSERT_LIBRARIES": "/tmp/evil.dylib"]))

        #expect(complete.isComplete)
        #expect(command == BackendCommand(
            executable: engine, arguments: ["--watch-parent", "detect"],
            environment: ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": "/Users/x", "TMPDIR": "/t", "LANG": "en_US.UTF-8",
                          "GL_UPSTREAM": "/App/Resources/upstream", "SHRAMKO_ADB": "/opt/homebrew/bin/adb"]))
    }

    @Test("Without it nothing changes")
    func absent() {
        #expect(toolchain([files, "/opt/homebrew/bin/adb"]).engine == nil)
        #expect(toolchain([files, "/opt/homebrew/bin/adb"]).missing.contains(.python))
        #expect(toolchain([files]).missing.contains(.upstream))
    }
}

@Suite("Hilfetexte")
struct GuidanceTests {
    @Test("Jeder Zustand hat einen Statustext", arguments: BackendState.allCases)
    func everyStateHasAStatus(state: BackendState) {
        #expect(!Guidance.status(for: state, kind: .stream).isEmpty)
    }

    @Test("Jeder Fehlercode des Backends hat eine eigene Hilfe",
          arguments: ["second_copy", "adb_missing", "ffmpeg_missing", "libusb_missing", "not_goggles3",
                      "two_goggles", "service_mode_failed", "adb_never_online", "deploy_safety_stop",
                      "deploy_failed", "deploy_refused", "encode_failed", "picture_stopped", "goggles_lost",
                      "tinkerglass", "usb_busy", "goggles_silent", "bad_options", "uninstall_failed",
                      "window_closed", "no_driver", "assistant_open", "film_refused"])
    func everyErrorCodeHasHelp(code: String) {
        let help = Guidance.help(forErrorCode: code)

        #expect(help != Guidance.help(forErrorCode: "internal"))
        #expect(!help.advice.isEmpty)
    }

    @Test("Ein unbekannter Code bekommt die allgemeine Hilfe")
    func unknownCode() {
        #expect(Guidance.help(forErrorCode: "???") == Guidance.help(forErrorCode: "internal"))
    }

    @Test("Für Homebrew-Werkzeuge gibt es einen Installationsbefehl, für mitgelieferte Teile nicht")
    func installCommands() {
        #expect(Guidance.installCommand(for: .adb) == "brew install --cask android-platform-tools")
        #expect(Guidance.installCommand(for: .ffmpeg) == "brew install ffmpeg")
        #expect(Guidance.installCommand(for: .backend) == nil)
    }
}
