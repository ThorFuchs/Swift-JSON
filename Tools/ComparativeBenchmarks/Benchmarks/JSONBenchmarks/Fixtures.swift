// SPDX-License-Identifier: Apache-2.0
import Foundation

// Deterministic, generated fixtures. No third-party corpus files are redistributed.

/// Vapor's own `content.*` benchmark model shape.
struct Item: Codable, Equatable, Sendable {
    let id: Int
    let name: String
    let price: Double
    let tags: [String]
}

/// A typical REST response: nested objects, optionals, Booleans, non-ASCII text.
struct Feed: Codable, Equatable, Sendable {
    struct Author: Codable, Equatable, Sendable {
        let id: Int64
        let handle: String
        let displayName: String
        let verified: Bool
        let followers: Int
        let bio: String?
    }
    struct Post: Codable, Equatable, Sendable {
        let id: Int64
        let author: Author
        let text: String
        let likes: Int
        let reposts: Int
        let sensitive: Bool
        let language: String
        let hashtags: [String]
        let replyTo: Int64?
    }
    let page: Int
    let hasMore: Bool
    let posts: [Post]
}

/// Number-heavy payload (GeoJSON-like coordinates).
struct Geometry: Codable, Equatable, Sendable {
    let type: String
    let name: String
    let coordinates: [[Double]]
}

private struct Generator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }
    mutating func int(_ bound: Int) -> Int { Int(next() % UInt64(bound)) }
    mutating func word() -> String {
        let syllables = ["ka", "lo", "mi", "ra", "su", "te", "vo", "ne", "zu", "ä", "ö", "é", "ß", "日本", "🦊"]
        return (0..<(2 + int(4))).map { _ in syllables[int(syllables.count)] }.joined()
    }
    mutating func sentence(_ words: Int) -> String { (0..<words).map { _ in word() }.joined(separator: " ") }
}

enum Fixtures {
    static func item(_ index: Int = 1) -> Item {
        Item(id: index, name: "Widget \(index)", price: Double(index * 100 + 99) / 100, tags: ["a", "b", "c"])
    }

    static func items(_ count: Int) -> [Item] { (1...count).map(item) }

    static func feed(posts count: Int) -> Feed {
        var random = Generator(state: 0x5EED)
        var authors: [Feed.Author] = []
        for index in 0..<50 {
            let bio: String? = index % 3 == 0 ? nil : random.sentence(12)
            authors.append(Feed.Author(id: 1_000_000 + Int64(index), handle: "user\(index)",
                                       displayName: random.sentence(2), verified: index % 7 == 0,
                                       followers: random.int(2_000_000), bio: bio))
        }
        let languages = ["de", "en", "ja", "fr"]
        var posts: [Feed.Post] = []
        for index in 0..<count {
            let author = authors[random.int(authors.count)]
            let text = random.sentence(10 + random.int(30))
            let likes = random.int(100_000), reposts = random.int(10_000)
            let sensitive = random.int(20) == 0
            let language = languages[random.int(languages.count)]
            var hashtags: [String] = []
            for _ in 0..<random.int(4) { hashtags.append(random.word()) }
            let replyTo: Int64? = index % 4 == 0 ? 9_000_000_000 + Int64(random.int(max(index, 1))) : nil
            posts.append(Feed.Post(id: 9_000_000_000 + Int64(index), author: author, text: text, likes: likes,
                                   reposts: reposts, sensitive: sensitive, language: language,
                                   hashtags: hashtags, replyTo: replyTo))
        }
        return Feed(page: 1, hasMore: true, posts: posts)
    }

    static func geometry(points count: Int) -> Geometry {
        var random = Generator(state: 0x6E0)
        var coordinates: [[Double]] = []
        for _ in 0..<count {
            let longitude = Double(random.int(36_000_000)) / 100_000 - 180
            let latitude = Double(random.int(18_000_000)) / 100_000 - 90
            coordinates.append([longitude, latitude])
        }
        return Geometry(type: "LineString", name: "Generated track", coordinates: coordinates)
    }
}
