// Which DJI goggles this program knows and what it may do with them. Pure data and lookups.
//
// Ported from orchestrator/device_profiles.py. The idea of a registry that refuses everything not
// explicitly identified as Goggles 3 comes from Zethrus (branch explore-goggles-n3-video-port).
// Part of Shramko Goggles Link (AGPL-3.0-or-later).

public enum GogglesModel: String, CaseIterable, Sendable {
    case goggles3 = "zv902"
    case integra = "zv901"
    case goggles2 = "zv900"
    case n3 = "zv300"

    public var name: String {
        switch self {
        case .goggles3: "DJI Goggles 3"
        case .integra: "DJI Goggles Integra"
        case .goggles2: "DJI Goggles 2"
        case .n3: "DJI Goggles N3"
        }
    }

    /// Why this program does not act on them; nil for the one model it does act on.
    public var refusal: String? {
        switch self {
        case .goggles3:
            nil
        case .integra, .goggles2:
            "the Windows program has an experimental path for it; progress: "
                + "https://github.com/AndriiShramko/shramko-goggles-link/discussions/18"
        case .n3:
            "Goggles N3 is not supported; the research is here: "
                + "https://github.com/AndriiShramko/shramko-goggles-link/issues/7"
        }
    }

    /// The model whose code is in an id such as "e3t_zv902". Nil for none, and for more than one:
    /// conflicting identities never resolve in favour of any model.
    public init?(identifiedIn text: String?) {
        guard let text = text?.lowercased() else { return nil }
        let bytes = Array(text.utf8)
        let hits = Self.allCases.filter { bytes.contains(Array($0.rawValue.utf8)) }
        guard hits.count == 1 else { return nil }
        self = hits[0]
    }

    /// The model a USB product string names ("Goggles3-<serial>"), or nil when it names none.
    public init?(productName: String?) {
        let head = (productName ?? "").prefix { $0 != "-" }.lowercased()
        let name = head.utf8.filter { $0 != UInt8(ascii: " ") && $0 != UInt8(ascii: "_") }
        if name.contains(Array("integra".utf8)) {
            self = .integra
        } else if name.contains(Array("n3".utf8)) {
            self = .n3
        } else if Self.names("goggles3", in: name) {
            self = .goggles3
        } else if Self.names("goggles2", in: name) {
            self = .goggles2
        } else {
            return nil
        }
    }

    /// `word` not followed by another digit ("goggles3", never "goggles30").
    private static func names(_ word: String, in name: [UInt8]) -> Bool {
        let pattern = Array(word.utf8)
        guard name.count >= pattern.count else { return false }
        return (0...(name.count - pattern.count)).contains { i in
            let end = i + pattern.count
            guard Array(name[i..<end]) == pattern else { return false }
            return end == name.count || !(UInt8(ascii: "0")...UInt8(ascii: "9")).contains(name[end])
        }
    }
}

/// What one USB interface is, from its descriptor.
public enum InterfaceTag: String, Sendable {
    case rndis, storage, adb, serial, bulk

    public init(class: UInt8, subclass: UInt8, protocol: UInt8) {
        switch (`class`, subclass, `protocol`) {
        case (0xE0, _, _), (0x02, 0x02, 0xFF), (0xEF, 0x04, 0x01): self = .rndis
        case (0x08, _, _): self = .storage
        case (0xFF, 0x42, 0x01): self = .adb
        case (0x02, _, _), (0x0A, _, _): self = .serial
        default: self = .bulk
        }
    }
}

/// What is known about a DJI device on USB before a single packet was sent to it.
public enum USBVerdict: Equatable, Sendable {
    /// Goggles 3 by their own name. The interfaces are no reason for doubt: Goggles 3 show the
    /// Integra's layout in their stock mode.
    case goggles3
    /// Another model by name or layout: nothing is sent to it.
    case other(GogglesModel?)
    /// Neither says: it may get the identity request and nothing else.
    case unknown

    public init(productName: String?, interfaces: [Int: InterfaceTag]) {
        let model = GogglesModel(productName: productName)
        if model == .goggles3 {
            self = .goggles3
        } else if model != nil || interfaces[0] == .rndis || interfaces[2] == .storage {
            self = .other(model)
        } else {
            self = .unknown
        }
    }
}
