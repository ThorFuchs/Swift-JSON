// SPDX-License-Identifier: Apache-2.0
import JSON

// Direct-path conformances in the shape `@JSONCodable` (Swift-JSON-Macros) generates:
// a static field table, declaration-order fields, optionals that decode null or an
// absent member as nil and are left out when nil. They are written by hand so this
// package needs no swift-syntax build; the `direct` benchmarks measure this path.

extension Item: JSONDecodable, JSONEncodable {
    static let fields = JSONFieldTable(["id", "name", "price", "tags"])
    static func decode(from reader: inout JSONReader) throws -> Item {
        var id: Int?, name: String?, price: Double?, tags: [String]?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: id = try reader.decode(Int.self)
            case 1: name = try reader.decode(String.self)
            case 2: price = try reader.decode(Double.self)
            case 3: tags = try reader.decode([String].self)
            default: try reader.skipValue()
            }
        }
        guard let id else { throw reader.missingField(0, in: fields) }
        guard let name else { throw reader.missingField(1, in: fields) }
        guard let price else { throw reader.missingField(2, in: fields) }
        guard let tags else { throw reader.missingField(3, in: fields) }
        return Item(id: id, name: name, price: price, tags: tags)
    }
    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields); try emitter.encode(id)
        try emitter.writeKey(1, in: Self.fields); try emitter.encode(name)
        try emitter.writeKey(2, in: Self.fields); try emitter.encode(price)
        try emitter.writeKey(3, in: Self.fields); try tags.encode(to: &emitter)
        try emitter.endObject()
    }
}

extension Feed.Author: JSONDecodable, JSONEncodable {
    static let fields = JSONFieldTable(["id", "handle", "displayName", "verified", "followers", "bio"])
    static func decode(from reader: inout JSONReader) throws -> Feed.Author {
        var id: Int64?, handle: String?, displayName: String?, verified: Bool?, followers: Int?, bio: String?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: id = try reader.decode(Int64.self)
            case 1: handle = try reader.decode(String.self)
            case 2: displayName = try reader.decode(String.self)
            case 3: verified = try reader.decode(Bool.self)
            case 4: followers = try reader.decode(Int.self)
            case 5: bio = try reader.decodeNil() ? nil : reader.decode(String.self)
            default: try reader.skipValue()
            }
        }
        guard let id else { throw reader.missingField(0, in: fields) }
        guard let handle else { throw reader.missingField(1, in: fields) }
        guard let displayName else { throw reader.missingField(2, in: fields) }
        guard let verified else { throw reader.missingField(3, in: fields) }
        guard let followers else { throw reader.missingField(4, in: fields) }
        return Feed.Author(id: id, handle: handle, displayName: displayName, verified: verified,
                           followers: followers, bio: bio)
    }
    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields); try emitter.encode(id)
        try emitter.writeKey(1, in: Self.fields); try emitter.encode(handle)
        try emitter.writeKey(2, in: Self.fields); try emitter.encode(displayName)
        try emitter.writeKey(3, in: Self.fields); try emitter.encode(verified)
        try emitter.writeKey(4, in: Self.fields); try emitter.encode(followers)
        if let bio { try emitter.writeKey(5, in: Self.fields); try emitter.encode(bio) }
        try emitter.endObject()
    }
}

extension Feed.Post: JSONDecodable, JSONEncodable {
    static let fields = JSONFieldTable(["id", "author", "text", "likes", "reposts", "sensitive",
                                        "language", "hashtags", "replyTo"])
    static func decode(from reader: inout JSONReader) throws -> Feed.Post {
        var id: Int64?, author: Feed.Author?, text: String?, likes: Int?, reposts: Int?, sensitive: Bool?
        var language: String?, hashtags: [String]?, replyTo: Int64?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: id = try reader.decode(Int64.self)
            case 1: author = try reader.decode(Feed.Author.self)
            case 2: text = try reader.decode(String.self)
            case 3: likes = try reader.decode(Int.self)
            case 4: reposts = try reader.decode(Int.self)
            case 5: sensitive = try reader.decode(Bool.self)
            case 6: language = try reader.decode(String.self)
            case 7: hashtags = try reader.decode([String].self)
            case 8: replyTo = try reader.decodeNil() ? nil : reader.decode(Int64.self)
            default: try reader.skipValue()
            }
        }
        guard let id else { throw reader.missingField(0, in: fields) }
        guard let author else { throw reader.missingField(1, in: fields) }
        guard let text else { throw reader.missingField(2, in: fields) }
        guard let likes else { throw reader.missingField(3, in: fields) }
        guard let reposts else { throw reader.missingField(4, in: fields) }
        guard let sensitive else { throw reader.missingField(5, in: fields) }
        guard let language else { throw reader.missingField(6, in: fields) }
        guard let hashtags else { throw reader.missingField(7, in: fields) }
        return Feed.Post(id: id, author: author, text: text, likes: likes, reposts: reposts,
                         sensitive: sensitive, language: language, hashtags: hashtags, replyTo: replyTo)
    }
    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields); try emitter.encode(id)
        try emitter.writeKey(1, in: Self.fields); try author.encode(to: &emitter)
        try emitter.writeKey(2, in: Self.fields); try emitter.encode(text)
        try emitter.writeKey(3, in: Self.fields); try emitter.encode(likes)
        try emitter.writeKey(4, in: Self.fields); try emitter.encode(reposts)
        try emitter.writeKey(5, in: Self.fields); try emitter.encode(sensitive)
        try emitter.writeKey(6, in: Self.fields); try emitter.encode(language)
        try emitter.writeKey(7, in: Self.fields); try hashtags.encode(to: &emitter)
        if let replyTo { try emitter.writeKey(8, in: Self.fields); try emitter.encode(replyTo) }
        try emitter.endObject()
    }
}

extension Feed: JSONDecodable, JSONEncodable {
    static let fields = JSONFieldTable(["page", "hasMore", "posts"])
    static func decode(from reader: inout JSONReader) throws -> Feed {
        var page: Int?, hasMore: Bool?, posts: [Post]?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: page = try reader.decode(Int.self)
            case 1: hasMore = try reader.decode(Bool.self)
            case 2: posts = try reader.decode([Post].self)
            default: try reader.skipValue()
            }
        }
        guard let page else { throw reader.missingField(0, in: fields) }
        guard let hasMore else { throw reader.missingField(1, in: fields) }
        guard let posts else { throw reader.missingField(2, in: fields) }
        return Feed(page: page, hasMore: hasMore, posts: posts)
    }
    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields); try emitter.encode(page)
        try emitter.writeKey(1, in: Self.fields); try emitter.encode(hasMore)
        try emitter.writeKey(2, in: Self.fields); try posts.encode(to: &emitter)
        try emitter.endObject()
    }
}

extension Geometry: JSONDecodable, JSONEncodable {
    static let fields = JSONFieldTable(["type", "name", "coordinates"])
    static func decode(from reader: inout JSONReader) throws -> Geometry {
        var type: String?, name: String?, coordinates: [[Double]]?
        var object = try reader.beginObject()
        while let field = try reader.nextField(in: fields, &object) {
            switch field {
            case 0: type = try reader.decode(String.self)
            case 1: name = try reader.decode(String.self)
            case 2: coordinates = try reader.decode([[Double]].self)
            default: try reader.skipValue()
            }
        }
        guard let type else { throw reader.missingField(0, in: fields) }
        guard let name else { throw reader.missingField(1, in: fields) }
        guard let coordinates else { throw reader.missingField(2, in: fields) }
        return Geometry(type: type, name: name, coordinates: coordinates)
    }
    func encode(to emitter: inout JSONEmitter) throws {
        try emitter.beginObject()
        try emitter.writeKey(0, in: Self.fields); try emitter.encode(type)
        try emitter.writeKey(1, in: Self.fields); try emitter.encode(name)
        try emitter.writeKey(2, in: Self.fields); try coordinates.encode(to: &emitter)
        try emitter.endObject()
    }
}
