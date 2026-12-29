import Foundation

/// The airlines and packs, read from the same airlines.json and packs.json as the Windows app.
public struct Catalogue: Sendable {
    public struct Clip: Codable, Sendable {
        public let id: String, title: String
        enum CodingKeys: String, CodingKey { case id = "Id", title = "Title" }
    }

    public struct Airline: Codable, Identifiable, Sendable {
        public let code: String, name: String, region: String
        public let music: Clip?, safety: Clip?
        public var id: String { code }
        enum CodingKeys: String, CodingKey { case code = "Code", name = "Name", region = "Region", music = "Music", safety = "Safety" }
    }

    public struct PackItem: Codable, Sendable {
        public let code: String, name: String, id: String, title: String
        enum CodingKeys: String, CodingKey { case code = "Code", name = "Name", id = "Id", title = "Title" }
    }

    public struct Pack: Codable, Identifiable, Sendable {
        public let kind: Kind, name: String, note: String, items: [PackItem]
        public var id: String { name }
        enum CodingKeys: String, CodingKey { case kind = "Kind", name = "Name", note = "Note", items = "Items" }

        /// The first four different airlines, for the logos on the pack's card.
        public var cover: [String] {
            items.reduce(into: [String]()) { codes, item in if codes.count < 4, !codes.contains(item.code) { codes.append(item.code) } }
        }
    }

    public let airlines: [Airline], packs: [Pack]
    public let logos: URL

    /// `folder` holds airlines.json, packs.json and logos/.
    public init(folder: URL) throws {
        func read<T: Decodable>(_ name: String) throws -> T {
            try JSONDecoder().decode(T.self, from: Data(contentsOf: folder.appendingPathComponent(name)))
        }
        airlines = try read("airlines.json")
        packs = try read("packs.json")
        logos = folder.appendingPathComponent("logos")
    }
}

public enum Kind: String, Codable, Sendable, CaseIterable {
    case music, safety
    public var folder: String { self == .music ? "Music" : "Videos" }
    public var fileExtension: String { self == .music ? "m4a" : "mp4" }
}

/// A clip that can be played. `file` is nil until it has been downloaded.
public struct Track: Codable, Equatable, Sendable {
    public let id: String, title: String
    public let file: String?
    public init(id: String, title: String, file: String? = nil) { self.id = id; self.title = title; self.file = file }
}

/// 3:05, or 1:02:03 from an hour up.
public func clock(_ seconds: Double) -> String {
    let total = seconds.isFinite ? max(0, Int(seconds)) : 0
    let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
}
