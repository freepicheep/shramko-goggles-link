import CoreGraphics
import Foundation
import Testing
@testable import GogglesLinkCore

@Suite("The list of people")
struct CommunityTests {
    private func parse(_ json: String) -> Community? {
        Community.parse(Data(json.utf8))
    }

    private func list(_ people: String, generated: String = "2026-12-10") -> String {
        #"{"schema": 1, "generated": "\#(generated)", "people": [\#(people)]}"#
    }

    private func person(_ fields: String) -> String {
        #"{"kinds": {"code": 1}, \#(fields)}"#
    }

    /// The file the app ships: this repository's own.
    private static let snapshot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../../assets/community.json").standardizedFileURL

    @Test("The list of this repository is read: everybody has a name and a page on GitHub")
    func readsTheShippedList() throws {
        let community = try #require(Community.parse(try Data(contentsOf: Self.snapshot)))

        #expect(community.people.count >= 30)
        #expect(!community.generated.isEmpty)
        #expect(community.author.url == ProjectLink.author.url)
        #expect(community.people.allSatisfy { !$0.name.isEmpty && !$0.what.isEmpty && $0.url?.host() == "github.com" })
        #expect(community.people.map { $0.name.lowercased() } == community.people.map { $0.name.lowercased() }.sorted())
    }

    @Test("The author of the Mac app is in the list, and the sheet can name that person once, above it")
    func theAuthorOfTheMacApp() throws {
        let community = try #require(Community.parse(try Data(contentsOf: Self.snapshot)))
        let author = try #require(community.people.first { $0.login.lowercased() == MacAppAuthor.login })

        #expect(author.name == MacAppAuthor.name)
        #expect(community.peopleBesideMacAuthor.count == community.people.count - 1)
        #expect(!community.peopleBesideMacAuthor.contains(author))
    }

    @Test("A person's own line is shown; without one, the newest thing the person did")
    func theLineOfAPerson() throws {
        let latest = """
            "latest": [{"date": "2026-12-01", "kind": "code", "what": "old"},
                       {"date": "2026-12-05", "kind": "review", "what": "new"},
                       {"date": "2026-12-09", "kind": "unknown", "what": "not ours"}]
            """
        let people = [person(#""login": "a", "what": "Own line", \#(latest)"#), person(#""login": "b", \#(latest)"#),
                      person(#""login": "c""#)]

        let community = try #require(parse(list(people.joined(separator: ","))))

        #expect(community.people.map(\.what) == ["Own line", "new", ""])
    }

    @Test("Broken or foreign data is no list", arguments: [
        "", "{", "[]", "null", "{\"schema\": 1}", "{\"schema\": 2, \"people\": []}", "{\"schema\": true, \"people\": []}",
        "{\"schema\": 1, \"people\": {}}", "<html></html>",
    ])
    func refusesOddData(json: String) {
        #expect(parse(json) == nil)
    }

    @Test("Data over 256 KB is not even read")
    func refusesLargeData() {
        let padding = String(repeating: " ", count: Community.maxBytes)

        #expect(parse(list("")) != nil)
        #expect(parse(list("") + padding) == nil)
    }

    @Test("Odd rows are left out, the rest stays")
    func skipsOddRows() throws {
        let rows = [#""text""#, "7", "{}", #"{"login": "nothing-done"}"#, #"{"login": "zero", "kinds": {"code": 0}}"#,
                    #"{"login": "yes", "kinds": {"code": true}}"#, person(#""login": "-bad login-""#),
                    person(#""login": "good", "name": "Good Person""#)]

        let community = try #require(parse(list(rows.joined(separator: ","))))

        #expect(community.people.map(\.name) == ["Good Person"])
    }

    @Test("A link to another place becomes the person's GitHub page", arguments: [
        "https://evil.example/x", "http://github.com/x", "javascript:alert(1)", "https://github.com.evil.example/",
        "https://user@github.com/x", "https://github.com:8080/x", "https://github.com\\\\@evil.example",
        "https://gist.github.com/x", "https://github%2ecom/x", "file:///etc/passwd",
    ])
    func refusesForeignLinks(link: String) throws {
        let community = try #require(parse(list(person(#""login": "someone", "url": "\#(link)""#))))

        #expect(community.people.first?.url?.absoluteString == "https://github.com/someone")
    }

    @Test("A host the data names counts only when the Windows program knows it too")
    func reviewHosts() throws {
        let row = person(#""name": "No login", "url": "https://www.youtube.com/watch?v=1""#)
        let other = person(#""name": "Other", "url": "https://evil.example/""#)
        let json = #"{"schema": 1, "review_hosts": ["youtube.com", "evil.example"], "people": [\#(row), \#(other)]}"#

        let community = try #require(parse(json))

        #expect(community.people.map(\.url?.absoluteString) == ["https://www.youtube.com/watch?v=1", nil])
    }

    @Test("Text is one plain line, no longer than its cap")
    func cleansText() {
        #expect(Community.cleanText("  a\u{0}b\n\tc\u{202E}d\u{200B}  e ", cap: 80) == "a b c d e")
        #expect(Community.cleanText(String(repeating: "x", count: 200), cap: 160).count == 160)
        #expect(Community.cleanText(String(repeating: "x", count: 200), cap: 160).hasSuffix("…"))
        #expect(Community.cleanText(7, cap: 80).isEmpty)
    }

    @Test("The list is never older than the one in the app")
    func keepsTheNewerList() throws {
        let old = try #require(parse(list(person(#""login": "a""#), generated: "2026-12-08")))
        let new = try #require(parse(list(person(#""login": "b""#), generated: "2026-12-10")))
        let empty = try #require(parse(list("", generated: "2026-12-11")))

        #expect(new.orNewer(old) == new)
        #expect(old.orNewer(new) == new)
        #expect(new.orNewer(empty) == new)
        #expect(new.orNewer(nil) == new)
    }

    // MARK: - The published list

    private struct Offline: Error {}

    @Test("The second address is asked when the first gives nothing good")
    func asksTheSecondAddress() async {
        let good = Data(list(person(#""login": "a""#)).utf8)

        let community = await CommunityFeed.load(get: { address in
            if address.host() == "raw.githubusercontent.com" { throw Offline() }
            return good
        })

        #expect(community?.people.count == 1)
    }

    @Test("No network, and data that is broken or too large: nothing, silently")
    func nothingWithoutGoodData() async {
        let large = Data(repeating: 0x20, count: Community.maxBytes + 1)

        let offline = await CommunityFeed.load(get: { _ in throw Offline() })
        let broken = await CommunityFeed.load(get: { _ in Data("{".utf8) })
        let tooLarge = await CommunityFeed.load(get: { _ in large })

        #expect(offline == nil)
        #expect(broken == nil)
        #expect(tooLarge == nil)
    }

    @Test("Every address the app opens or asks is https; the pages are the project's own, the invite is Discord's")
    func addressesAreOurs() {
        #expect(CommunityFeed.addresses.allSatisfy { $0.hasPrefix("https://") })
        for link in ProjectLink.allCases where link != .discord {
            #expect(link.url.absoluteString.hasPrefix("https://github.com/AndriiShramko"))
        }
        #expect(ProjectLink.discord.url.absoluteString.hasPrefix("https://discord.gg/"))
    }
}

@Suite("One window")
struct OneWindowTests {
    @Test("Where a window is, from its entry in the system's list")
    func presence() {
        #expect(WindowPresence(entry: nil) == .closed)
        #expect(WindowPresence(entry: ["kCGWindowNumber": 7]) == .away)
        #expect(WindowPresence(entry: [kCGWindowIsOnscreen as String: false]) == .away)
        #expect(WindowPresence(entry: [kCGWindowIsOnscreen as String: true]) == .onScreen)
        #expect(WindowPresence.isOrdinary([kCGWindowLayer as String: 0]))
        #expect(!WindowPresence.isOrdinary([kCGWindowLayer as String: 25]))
    }

    @Test("A still picture is repeated; a window that is away and silent becomes black, never a frozen picture")
    func blackInPlaceOfAFrozenPicture() {
        #expect(PictureHold.next(isWindowAway: false, secondsWithoutNew: 600, hasPicture: true) == .last)
        #expect(PictureHold.next(isWindowAway: true, secondsWithoutNew: 0.1, hasPicture: true) == .last)
        #expect(PictureHold.next(isWindowAway: true, secondsWithoutNew: 1.1, hasPicture: true) == .black)
        #expect(PictureHold.next(isWindowAway: true, secondsWithoutNew: 1.1, hasPicture: false) == .black)
        #expect(PictureHold.next(isWindowAway: false, secondsWithoutNew: 1.1, hasPicture: false) == .nothing)
    }

    @Test("FramePacer never exceeds target fps or double-sends on 120 Hz or jittery input")
    func framePacerNeverExceedsTargetRate() {
        var pacer = FramePacer(fps: 100)
        // First arrival sends immediately.
        #expect(pacer.arrived(at: 10.000) == .sendLatest(nextDelay: 0.010))

        // 120 Hz ProMotion arrival 8.33 ms later must wait instead of double-sending.
        if case .wait(let delay) = pacer.arrived(at: 10.00833) {
            #expect(abs(delay - 0.00167) < 0.0001)
        } else {
            Issue.record("expected wait for early 120 Hz frame")
        }

        // Early timer wakeup (0.1 ms early) still waits.
        if case .wait(let delay) = pacer.tick(at: 10.0099, isWindowAway: false, secondsWithoutNew: 0.0016, hasPicture: true) {
            #expect(abs(delay - 0.0001) < 0.00005)
        } else {
            Issue.record("expected wait on early timer wakeup")
        }

        // On-time tick sends the buffered fresh frame.
        #expect(pacer.tick(at: 10.0101, isWindowAway: false, secondsWithoutNew: 0.0018, hasPicture: true)
            == .sendLatest(nextDelay: 0.010))

        // Arrival 1 ms after a tick repeat must wait 9 ms instead of bursting.
        if case .wait(let delay) = pacer.arrived(at: 10.0111) {
            #expect(abs(delay - 0.009) < 0.0001)
        } else {
            Issue.record("expected wait after tick")
        }

        // Simulate 1 second of 120 Hz arrivals + ticks: strictly <= 100 frames and every gap >= 10 ms.
        var sim = FramePacer(fps: 100)
        var sentTimes: [Double] = []
        var nextTick = 0.010
        var nextCapture = 0.0
        var lastCapture = 0.0
        for _ in 0..<400 {
            let now = min(nextCapture, nextTick)
            if now >= 1.0 { break }
            let action: FramePacer.Action
            if nextCapture <= nextTick {
                lastCapture = now
                action = sim.arrived(at: now)
                nextCapture += 1.0 / 120.0
            } else {
                action = sim.tick(at: now, isWindowAway: false, secondsWithoutNew: now - lastCapture, hasPicture: true)
            }
            switch action {
            case .sendLatest(let delay), .sendBlack(let delay):
                sentTimes.append(now)
                nextTick = now + delay
            case .wait(let delay):
                nextTick = now + delay
            }
        }
        #expect(sentTimes.count <= 100)
        #expect(sentTimes.count >= 99)
        for pair in zip(sentTimes, sentTimes.dropFirst()) {
            #expect(pair.1 - pair.0 >= 0.010 - 1e-9)
        }
    }

    @Test("One window is encoded by the app itself, so no other encoder is asked for")
    func noOtherEncoderForAWindow() {
        let settings = StreamSettings(encoder: .x264)

        #expect(settings.senderArguments.contains("--encoder"))
        #expect(!settings.with(windowID: 7).senderArguments.contains("--encoder"))
    }

    @Test("A closed window has its own words")
    func aClosedWindowHasItsOwnWords() {
        let help = Guidance.help(forErrorCode: "window_closed")

        #expect(help.title == "The window you chose was closed")
        #expect(help.title != Guidance.help(forErrorCode: "encode_failed").title)
    }
}
