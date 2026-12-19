import Foundation

/// What the app asks of the running engine while the picture follows the head: one line on its standard input.
public enum HeadRequest: Equatable, Sendable {
    case recenter, play, pause
    case skip(Int)
    case angle(Double), size(Double)

    public var line: String {
        switch self {
        case .recenter: "recenter"
        case .play: "play"
        case .pause: "pause"
        case .skip(let seconds): "skip \(seconds)"
        case .angle(let degrees): "angle \(degrees)"
        case .size(let degrees): "size \(degrees)"
        }
    }
}
