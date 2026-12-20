// Community directory loader for assets/community.json.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public struct CommunityAuthor: Codable, Equatable, Sendable {
    public let about: String
    public let login: String
    public let name: String
    public let url: String
}

public struct CommunityJoinItem: Codable, Equatable, Sendable {
    public let action: String
    public let how: String
    public let link: String
    public let screen: String?
}

public struct CommunityContribution: Codable, Equatable, Sendable {
    public let date: String
    public let kind: String
    public let link: String
    public let what: String
}

public struct CommunityPerson: Codable, Equatable, Sendable {
    public let area: String?
    public let kinds: [String: Int]?
    public let latest: [CommunityContribution]?
    public let login: String
    public let name: String
    public let tier: String?
    public let url: String
    public let what: String?
}

public struct CommunityFeed: Codable, Equatable, Sendable {
    public let author: CommunityAuthor
    public let generated: String
    public let join: [CommunityJoinItem]
    public let people: [CommunityPerson]
}

public enum CommunityDirectory {
    public static func load(from url: URL) throws -> CommunityFeed {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(CommunityFeed.self, from: data)
    }

    public static func decode(_ data: Data) throws -> CommunityFeed {
        try JSONDecoder().decode(CommunityFeed.self, from: data)
    }
}
