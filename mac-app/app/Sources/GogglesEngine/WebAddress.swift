import Foundation

/// What the web window opens first.
enum WebAddress {
    /// As the Python's `--web360`: deovr, youtube, or an address; here also the FPV simulator. nil = none of these.
    static func start(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespaces)
        switch text.lowercased() {
        case "youtube": return URL(string: "https://www.youtube.com/results?search_query=360+video")
        case "deovr": return marked(URL(string: "https://deovr.com/"))
        case "simulator": return URL(string: "https://gsfpv.flyreelstudio.eu/en/fly/")
        default: break
        }
        let hasScheme = text.contains("://")
        guard let url = URL(string: hasScheme ? text : "https://" + text), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host(), host.contains("."), !text.contains(" ") else { return nil }
        return marked(url)
    }

    /// DeoVR hears where the visit comes from, as in the Python (README, "Marks on DeoVR addresses").
    private static func marked(_ url: URL?) -> URL? {
        guard let url, let host = url.host()?.lowercased(), host == "deovr.com" || host.hasSuffix(".deovr.com"),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              !(parts.queryItems ?? []).contains(where: { $0.name.lowercased().hasPrefix("utm_") }) else { return url }
        let marks = "utm_source=shramko_goggles_link&utm_medium=app&utm_campaign=web360"
        parts.percentEncodedQuery = [parts.percentEncodedQuery, marks].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "&")
        return parts.url
    }
}
