import Foundation
import Observation

/// Downloads one clip into a folder and returns its file name.
public typealias Fetch = @Sendable (Kind, URL, Track, @escaping @Sendable (Double) -> Void) async throws -> String

/// Everything of one kind (music or safety videos): its airlines, packs, folder and the index of what has been downloaded.
@MainActor @Observable public final class Shelf {
    public let kind: Kind, folder: URL, airlines: [Catalogue.Airline], packs: [Catalogue.Pack]
    /// Each airline's current clip, by airline code.
    public private(set) var tracks: [String: Track] = [:]
    /// Percent done of every running download, by clip id.
    public private(set) var progress: [String: Double] = [:]
    /// Downloads by clip id, and clips the user chose by airline code.
    @ObservationIgnored private var saved: [String: Track] = [:]
    @ObservationIgnored private var running: [String: Task<Track, Error>] = [:]
    @ObservationIgnored private let fetch: Fetch

    public init(kind: Kind, catalogue: Catalogue, data: URL, fetch: @escaping Fetch) throws {
        self.kind = kind
        self.fetch = fetch
        folder = data.appendingPathComponent(kind.folder)
        airlines = catalogue.airlines
        packs = catalogue.packs.filter { $0.kind == kind }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: index.path) {
            saved = try JSONDecoder().decode([String: Track].self, from: Data(contentsOf: index))
        }
        for airline in airlines {
            if let own = saved[airline.code], exists(own) {
                tracks[airline.code] = own
            } else if let clip = kind == .music ? airline.music : airline.safety {
                tracks[airline.code] = resolve(id: clip.id, title: clip.title)
            }
        }
    }

    private var index: URL { folder.appendingPathComponent("library.json") }
    private func exists(_ track: Track) -> Bool { url(of: track).map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
    public func url(of track: Track) -> URL? { track.file.map { folder.appendingPathComponent(($0 as NSString).lastPathComponent) } }

    /// The downloaded copy of a clip if there is one, otherwise the clip still to be downloaded.
    public func resolve(id: String, title: String) -> Track {
        saved.values.first { $0.id == id && exists($0) } ?? Track(id: id, title: title)
    }

    /// Downloads the clip once, however many places ask for it at the same time.
    public func get(_ track: Track) async throws -> Track {
        let have = track.file != nil ? track : resolve(id: track.id, title: track.title)
        if have.file != nil { return have }
        if let task = running[track.id] { return try await task.value }
        let task = Task { try await download(track) }
        running[track.id] = task
        return try await task.value
    }

    private func download(_ track: Track) async throws -> Track {
        progress[track.id] = 0
        defer { running[track.id] = nil; progress[track.id] = nil }
        let file = try await fetch(kind, folder, track) { [weak self] percent in
            Task { @MainActor in if self?.progress[track.id] != nil { self?.progress[track.id] = percent } }
        }
        let done = Track(id: track.id, title: track.title, file: file)
        saved[track.id] = done
        try save()
        for (code, waiting) in tracks where waiting.id == track.id { tracks[code] = done }
        return done
    }

    /// Makes the track this airline's own and removes the file it replaces if nothing else uses it.
    public func assign(_ track: Track, to code: String) throws {
        let old = tracks[code]
        saved[code] = track
        tracks[code] = track
        if let old, let file = url(of: old), old.file != track.file,
           !packs.contains(where: { $0.items.contains { $0.id == old.id } }), !tracks.values.contains(where: { $0.file == old.file }) {
            saved = saved.filter { $0.value.file != old.file }
            if exists(old) { try FileManager.default.removeItem(at: file) }
        }
        try save()
    }

    private func save() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(saved).write(to: index, options: .atomic)
    }
}
