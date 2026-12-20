import Foundation
import Testing
import GogglesLinux
import GogglesProtocol
import GogglesUSB

private final class DummyLink: BulkLink, @unchecked Sendable {
    let endpoints = Duml.endpoints[0]
    let interface = 4
    func open() throws(USBError) {}
    func close() {}
    func write(_ packet: [UInt8], timeoutMilliseconds: Int) throws(USBError) {}
    func read(timeoutMilliseconds: Int) throws(USBError) -> [UInt8] { [] }
}

private struct EmptyBus: USBBus, Sendable {
    func devices() throws(USBError) -> [USBDeviceDescription] { [] }
    func link(to device: USBDeviceDescription, interface: Int, endpoints: Duml.Endpoints) throws(USBError) -> DummyLink {
        DummyLink()
    }
}

@Suite("Linux CLI, Capture Arguments & Instance Lock")
struct LinuxAppTests {
    @Test("LinuxRequest parses run, bridge, phone, analog, report, and rejects bad flags")
    func requestParsing() throws {
        let runReq = try LinuxRequest(["run", "--capture", "pipewire", "--encoder", "nvenc", "--fps", "100", "--mbit", "24"])
        #expect(runReq.command == .run)
        #expect(runReq.capture == .pipewire)
        #expect(runReq.encoder == .nvenc)
        #expect(runReq.effectiveFPS == 100)
        #expect(runReq.effectiveMegabits == 24.0)

        let bridgeReq = try LinuxRequest(["bridge", "--goggles2-consent"])
        #expect(bridgeReq.command == .bridge)
        #expect(bridgeReq.effectiveFPS == 60)
        #expect(bridgeReq.effectiveMegabits == 16.0)
        #expect(bridgeReq.goggles2Consent == true)

        let phoneReq = try LinuxRequest(["phone", "--phone-bind", "192.168.1.50", "--phone-port", "42425", "--phone-code", "1234", "--phone-fps", "60"])
        #expect(phoneReq.command == .phone)
        #expect(phoneReq.phoneBind == "192.168.1.50")
        #expect(phoneReq.phoneCode == "1234")
        #expect(phoneReq.phoneFPS == 60)

        let analogReq = try LinuxRequest(["analog", "install", "--accept-risk"])
        #expect(analogReq.command == .analog)
        #expect(analogReq.analogAction == .install)
        #expect(analogReq.acceptRisk == true)

        #expect(throws: LinuxRequest.Problem.self) {
            _ = try LinuxRequest(["bogus"])
        }
    }

    @Test("ffmpegArguments enforces Goggles 3 encoder constraints (1080p, 0 B-frames, 1 ref, AUD)")
    func ffmpegEncoderConstraints() {
        let x11Args = LinuxCaptureSource.ffmpegArguments(
            mode: .x11, encoder: .x264, display: ":0.0", fps: 100, megabits: 30, keyframeSeconds: 1
        )
        #expect(x11Args.contains("x11grab"))
        #expect(x11Args.contains("scale=1920:1080,format=yuv420p"))
        #expect(x11Args.contains("libx264"))
        #expect(x11Args.contains("-bf"))
        #expect(x11Args.contains("-refs"))
        #expect(x11Args.contains("h264_metadata=aud=insert"))

        let pwArgs = LinuxCaptureSource.ffmpegArguments(
            mode: .pipewire, encoder: .nvenc, display: ":0.0", fps: 60, megabits: 20, keyframeSeconds: 1
        )
        #expect(pwArgs.contains("nv12"))
        #expect(pwArgs.contains("h264_nvenc"))

        let testArgs = LinuxCaptureSource.ffmpegArguments(
            mode: .test, encoder: .vaapi, display: ":0.0", fps: 50, megabits: 16, keyframeSeconds: 1
        )
        #expect(testArgs.contains("testsrc2=size=1920x1080:rate=50"))
        #expect(testArgs.contains("h264_vaapi"))
    }

    @Test("LinuxInstanceLock allows one holder and blocks a second concurrent copy")
    func instanceLock() {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("sgl-lock-\(UUID().uuidString).lock")
        defer { try? FileManager.default.removeItem(at: path) }
        let first = LinuxInstanceLock(path: path)
        #expect(first != nil)
        let second = LinuxInstanceLock(path: path)
        #expect(second == nil)
        first?.release()
        let third = LinuxInstanceLock(path: path)
        #expect(third != nil)
        third?.release()
    }

    @Test("LinuxProgram handles help, report ZIP creation, and analog consent gate")
    func programCommands() throws {
        let outDir = FileManager.default.temporaryDirectory.appendingPathComponent("linux-prog-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outDir) }
        let zipPath = outDir.appendingPathComponent("report.zip").path

        let messages = Locked<[String]>([])
        let rcReport = LinuxProgram.run(["report", "--output-file", zipPath], bus: EmptyBus(), say: { msg in
            messages.with { $0.append(msg) }
        })
        #expect(rcReport == 0)
        #expect(!messages.value.isEmpty)
        #expect(FileManager.default.fileExists(atPath: zipPath))

        let rcRefused = LinuxProgram.run(["analog", "install"], bus: EmptyBus(), say: { _ in })
        #expect(rcRefused == 2)
    }
}
