import AppKit
import Foundation
import GogglesProtocol
import GogglesSession
import GogglesView
import Testing
import WebKit
@testable import GogglesEngine

@Suite("A website with 360° films")
struct WebTests {
    @Test(arguments: [
        ("youtube", "https://www.youtube.com/results?search_query=360+video"), ("Simulator", "https://gsfpv.flyreelstudio.eu/en/fly/"),
        ("www.youtube.com/watch?v=abc", "https://www.youtube.com/watch?v=abc"), ("http://a.example/x", "http://a.example/x"),
        ("deovr", "https://deovr.com/?utm_source=shramko_goggles_link&utm_medium=app&utm_campaign=web360"),
        ("deovr.com/00ypyv?a=1#t", "https://deovr.com/00ypyv?a=1&utm_source=shramko_goggles_link&utm_medium=app&utm_campaign=web360#t"),
        ("https://deovr.com/x?UTM_source=me", "https://deovr.com/x?UTM_source=me"), ("https://notdeovr.com/", "https://notdeovr.com/"),
    ])
    func addresses(typed: String, opened: String) { #expect(WebAddress.start(typed)?.absoluteString == opened) }

    @Test(arguments: ["", "hello", "two words.com", "file:///etc/passwd", "javascript:alert(1)", "ftp://a.example"])
    func noAddress(typed: String) { #expect(WebAddress.start(typed) == nil) }

    @MainActor @Test(arguments: [NSSize(width: 1512, height: 919), NSSize(width: 3840, height: 2100), NSSize(width: 1280, height: 700)])
    func thePageHasTheGogglesShape(screen: NSSize) {
        let page = WebWindow.pageSize(on: screen)
        #expect(page.width * 9 == page.height * 16 && page.width <= min(screen.width, 1920) && page.height <= screen.height - 72)
    }

    /// A page that answers slowly gets the newest pose next, not every one.
    @Test func onlyTheNewestPoseWaits() {
        let sent = Locked<[Double]>([]), answers = Locked<[@Sendable () -> Void]>([])
        let turner = WebTurner(predictMilliseconds: 0) { view, done in
            sent.with { $0.append(view.yaw.rounded()) }
            answers.with { $0.append(done) }
        }
        for step in 0..<20 { turner.turn(pose(yaw: Double(step) * 2, at: Double(step) * 0.5), at: Double(step) * 0.5) }
        #expect(sent.value.count == 2)
        answers.value.first?()
        #expect(sent.value.count == 3 && sent.value[2] > 30, "\(sent.value)")
        turner.recenter()
        turner.turn(pose(yaw: 38, at: 10.5), at: 10.5)
        answers.value[1]()
        #expect(sent.value.last == 0, "\(sent.value)")
    }

    private func pose(yaw: Double, at time: Double) -> Eyepiece.Pose {
        .init(time: UInt64(time * 1_000_000), yaw: Float(yaw), pitch: 0, roll: 0)
    }
}

/// The page's part, in Apple's web view but without the network: pages that look like the sites to the script.
@Suite("What runs in the page", .serialized)
@MainActor
struct WebScriptTests {
    /// Loads a page under a site's address, with `before` running ahead of the script.
    private func page(_ address: String, _ html: String, before: String = "") async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let said = "window.said=[];"
        for source in [said + before, WebScript.source.replacingOccurrences(of: "webkit.messageHandlers.head.postMessage(message)", with: "said.push(message)")] {
            configuration.userContentController.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 360), configuration: configuration)
        web.loadHTMLString("<html><head></head><body>\(html)</body></html>", baseURL: URL(string: address))
        for _ in 0..<200 { if !web.isLoading { break }; try await Task.sleep(for: .milliseconds(50)) }
        return web
    }

    private func run(_ script: String, in web: WKWebView) async throws -> [Double] {
        let result = try await web.callAsyncJavaScript(script, contentWorld: .page)
        return try #require(result as? [NSNumber]).map(\.doubleValue)
    }

    private let youTube = """
    <div id=movie_player class=ad-showing></div><script>
      const p = document.getElementById('movie_player'); window.calls = [];
      p.getSphericalProperties = () => window.flat ? {} : {yaw: 0, pitch: 0, roll: 0, fov: 100};
      p.setSphericalProperties = v => calls.push(v);
    </script>
    """

    @Test func youTube_turnsTheOtherWayAndWaitsForAdvertisements() async throws {
        let web = try await page("https://www.youtube.com/watch?v=x", youTube)
        let seen = try await run("""
        __head.look(); __head.turn(40, 10, 5); const during = calls.length;
        p.classList.remove('ad-showing'); __head.look(); __head.wider(80); calls.length = 0;
        __head.turn(40, 10, 5); const c = calls[0], wide = p.getBoundingClientRect().width === innerWidth;
        window.flat = true; __head.look();
        return [during, c.yaw, c.pitch, c.roll, c.fov, wide ? 1 : 0, said[said.length - 1].mode === '' ? 1 : 0];
        """, in: web)
        #expect(seen == [0, 320, 10, -5, 80, 1, 1])
    }

    @Test func theSimulatorHearsTheHead_onItsOwnPageOnly() async throws {
        let script = """
        const heard = []; addEventListener('shramko-headpose', e => heard.push(e.detail.yaw, e.detail.pitch, e.detail.roll));
        __head.look(); __head.turn(40, 10, 5); return heard;
        """
        #expect(try await run(script, in: page("https://gsfpv.flyreelstudio.eu/en/fly/", "")) == [40, 10, 5])
        #expect(try await run(script, in: page("https://gsfpv.flyreelstudio.eu/en/", "")) == [])
    }

    /// A canvas that looks like DeoVR's film element; red tells the place across, green the place down.
    private static func film(_ width: Int, _ height: Int, name: String) -> String {
        """
        { const make = Document.prototype.createElement;
          Document.prototype.createElement = function (name, ...rest) {
            if (name !== 'video') return make.call(this, name, ...rest);
            const c = make.call(this, 'canvas'); c.width = \(width); c.height = \(height);
            const g = c.getContext('2d'), d = g.createImageData(\(width), \(height));
            for (let y = 0, i = 0; y < \(height); y++) for (let x = 0; x < \(width); x++, i += 4) {
              d.data[i] = 255 * x / \(width); d.data[i + 1] = 255 * y / \(height); d.data[i + 3] = 255; }
            g.putImageData(d, 0, 0);
            return Object.assign(c, {videoWidth: \(width), videoHeight: \(height), readyState: 4, error: null, paused: false,
              currentTime: 3, currentSrc: 'https://cdn-vr.deovr.com/full/\(name)?Expires=1',
              play() { this.paused = false; }, pause() { this.paused = true; }});
          }; }
        """
    }

    private static func described(_ layout: String) -> String {
        """
        <script>window.x = [{id:"7",label:"other",projectionParams:{format:9,projection:9,viewAngle:9}},\
        {id:"42",label:"a",channel:{id:"6f",label:"b"},projectionParams:{\(layout)}}]; window.film = document.createElement('video');</script>
        """
    }

    /// Headless VMs without GPU/Metal may expose a WebGL2 context that returns null from `createShader`.
    private func hasWebGL2Shaders(in web: WKWebView) async throws -> Bool {
        let ok = try await run("""
        const c = document.createElement('canvas'), g = c.getContext('webgl2');
        return [g && g.createProgram() && g.createShader(g.VERTEX_SHADER) ? 1 : 0];
        """, in: web)
        return ok == [1]
    }

    /// The page draws what `FilmProjection` says, in every layout and wherever the head looks.
    @Test func deoVR_drawsLikeTheCheckedMaths() async throws {
        for (text, layout) in [("format:0,viewAngle:360,projection:0", FilmLayout()),
                               ("format:2,projection:0,viewAngle:180", FilmLayout(isHalf: true, stereo: .sideBySide)),
                               ("format:1,projection:0,viewAngle:360", FilmLayout(stereo: .topBottom))] {
            let web = try await page("https://deovr.com/x", Self.described(text), before: Self.film(1024, 512, name: "42_2160p.mp4"))
            guard try await hasWebGL2Shaders(in: web) else { return }
            let projection = FilmProjection(layout: layout, degreesAcross: 90)
            _ = try await run("__head.look(); await 0; __head.look(); __head.wider(90); return [];", in: web)
            for head in [HeadAngles(), HeadAngles(yaw: 100, pitch: 30, roll: 10), HeadAngles(yaw: -60, pitch: -40, roll: -20)] {
                let seen = try await run("""
                const c = [...document.querySelectorAll('canvas')].pop(), g = c.getContext('webgl2'), out = [c.width, c.height];
                __head.turn(\(head.yaw), \(head.pitch), \(head.roll)); __head.draw();
                for (let y = 1; y < 8; y++) for (let x = 1; x < 8; x++) {
                  const px = new Uint8Array(4), [a, b] = [c.width * x / 8 | 0, c.height * y / 8 | 0];
                  g.readPixels(a, c.height - 1 - b, 1, 1, g.RGBA, g.UNSIGNED_BYTE, px); out.push(a, b, px[0], px[1]); }
                return out;
                """, in: web)
                let (width, height) = (seen[0], seen[1])
                #expect(width >= 640 && seen.count == 2 + 49 * 4)
                for i in stride(from: 2, to: seen.count, by: 4) {
                    let at = projection.source(ofX: seen[i] + 0.5, y: seen[i + 1] + 0.5, width: width, height: height, view: head)
                    guard let at else {
                        #expect(seen[i + 2] == 0 && seen[i + 3] == 0)
                        continue
                    }
                    // Where the film's edges meet, the colours jump.
                    guard (0.01...0.99).contains(at.u), layout.stereo != .sideBySide || at.u < 0.49 else { continue }
                    #expect(abs(seen[i + 2] - 255 * at.u) < 3 && abs(seen[i + 3] - 255 * at.v) < 3, "\(text) \(head) \(seen[i...(i + 3)])")
                }
            }
        }
    }

    @Test(arguments: [("42_2160p.mp4", "format:0,projection:1,viewAngle:360", "layout"), ("42_300p.mp4", "format:0,projection:0,viewAngle:360", "")])
    func deoVR_leavesAlone(file: String, layout: String, note: String) async throws {
        let web = try await page("https://deovr.com/x", Self.described(layout), before: Self.film(64, 32, name: file))
        let seen = try await run("""
        __head.look(); await 0; __head.look(); const last = said[said.length - 1];
        return [last.mode === '' ? 1 : 0, last.note === '\(note)' ? 1 : 0, document.querySelectorAll('canvas').length];
        """, in: web)
        #expect(seen == [1, 1, 0])
    }

    /// Not before it plays, and back to the page with Esc until it is asked for again.
    @Test func deoVR_comesAndGoes() async throws {
        let web = try await page("https://deovr.com/x", Self.described("format:0,projection:0,viewAngle:360"),
                                 before: Self.film(64, 32, name: "42_2160p.mp4"))
        guard try await hasWebGL2Shaders(in: web) else { return }
        let seen = try await run("""
        const there = async () => { __head.look(); await 0; __head.look(); return document.querySelectorAll('canvas').length; };
        const key = k => dispatchEvent(new KeyboardEvent('keydown', {key: k, cancelable: true}));
        film.paused = true; const all = [await there()];
        film.paused = false; all.push(await there());
        __head.pause(); all.push(film.paused ? 1 : 0, await there());
        key('r'); all.push(said[said.length - 1].key === 'recenter' ? 1 : 0);
        key('Escape'); all.push(await there()); __head.enter(); all.push(await there());
        return all;
        """, in: web)
        #expect(seen == [0, 1, 1, 1, 1, 0, 1])
    }
}
