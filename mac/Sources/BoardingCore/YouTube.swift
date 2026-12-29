import Foundation

public struct Found: Identifiable, Equatable, Sendable {
    public let id: String, title: String, info: String
    public init(id: String, title: String, info: String) { self.id = id; self.title = title; self.info = info }
}

/// Searches YouTube and downloads clips with yt-dlp, ffmpeg and deno.
public struct YouTube: Sendable {
    public static let limited = Problem("YouTube is limiting downloads from this connection. Try again in a while.")
    private static let loudness = "loudnorm=I=-18:TP=-1.5:LRA=11"  // evens out the volume between clips
    private static let longestMusic = "900"
    private static let retryDelays: [Double] = [6, 15]
    private let tools: Tools

    public init(tools: URL) { self.tools = Tools(folder: tools) }

    public func search(_ words: String) async throws -> [Found] {
        let query = try Self.query(words)
        let json = try await ask(["--flat-playlist", "--no-playlist", "--dump-single-json", "--", query])
        return try Self.results(Data(json.utf8))
    }

    /// Words become a search; a YouTube link is used as it is.
    static func query(_ words: String) throws -> String {
        guard words.lowercased().hasPrefix("http") else { return "ytsearch12:" + words }
        let host = URL(string: words)?.host?.lowercased() ?? ""
        guard host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com") else { throw Problem("Only YouTube links work here.") }
        return words
    }

    private struct Entry: Decodable { let id: String?, title: String?, channel: String?, duration: Double?, entries: [Entry]? }
    static func results(_ json: Data) throws -> [Found] {
        let root = try JSONDecoder().decode(Entry.self, from: json)
        return (root.entries ?? [root]).compactMap { entry in
            guard let id = entry.id, let duration = entry.duration else { return nil }
            return Found(id: id, title: entry.title ?? id, info: [clock(duration), entry.channel].compactMap { $0 }.joined(separator: "   "))
        }
    }

    /// Downloads one clip into the folder and returns its file name.
    @Sendable public func fetch(_ kind: Kind, into folder: URL, _ track: Track, progress: @escaping @Sendable (Double) -> Void) async throws -> String {
        let files = FileManager.default, video = kind == .safety
        let work = folder.appendingPathComponent("." + track.id), name = track.id + "." + kind.fileExtension
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }
        let format = video ? "bv[vcodec^=avc1][height<=720]+ba[ext=m4a]/b[ext=mp4]" : "ba[ext=m4a]/b[ext=mp4]"
        let meter = Meter(video: video)
        try await ask(["-f", format] + (video ? ["--merge-output-format", "mp4"] : []) + [
            "--no-playlist", "--newline", "--progress", "--progress-template", "download:PCT %(progress._percent_str)s",
            "-o", work.appendingPathComponent("clip.%(ext)s").path, "--", "https://www.youtube.com/watch?v=" + track.id,
        ]) { line in if let percent = meter.read(line) { progress(percent) } }
        guard let source = try files.contentsOfDirectory(at: work, includingPropertiesForKeys: nil).first(where: { $0.pathExtension != "part" }) else {
            throw Problem("YouTube sent nothing for that clip. Try another one.")
        }
        let even = work.appendingPathComponent("even." + kind.fileExtension)
        try await run(tools.ffmpeg, ["-v", "error", "-nostdin", "-y", "-i", source.path] + (video ? ["-c:v", "copy"] : ["-vn", "-t", Self.longestMusic]) + [
            "-map_metadata", "-1", "-af", Self.loudness, "-ar", "48000", "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", even.path,
        ])
        let target = folder.appendingPathComponent(name)
        try? files.removeItem(at: target)
        try files.moveItem(at: even, to: target)
        return name
    }

    // A limited connection often works again moments later, so wait and retry twice. Any other failure with an
    // old yt-dlp gets one retry with the newest one, because YouTube changes often.
    @discardableResult
    private func ask(_ arguments: [String], onLine: (@Sendable (String) -> Void)? = nil) async throws -> String {
        try await tools.ready()
        let all = ["--ignore-config", "--no-warnings", "--js-runtimes", "deno:" + tools.deno.path, "--ffmpeg-location", tools.ffmpeg.path] + arguments
        var delays = Self.retryDelays[...]
        while true {
            do {
                return try await run(tools.ytDlp, all, onLine: onLine)
            } catch let problem as Problem where problem == Self.limited {
                guard let delay = delays.popFirst() else { throw problem }
                try await Task.sleep(for: .seconds(delay))
            } catch let problem as Problem {
                guard await tools.ytDlpIsStale() else { throw problem }
                try await tools.updateYtDlp()
            }
        }
    }

    static func explain(_ error: String) -> Problem {
        if error.contains("not a bot") || error.contains("429") { return limited }
        if error.contains("Video unavailable") || error.contains("Private video") { return Problem("That video is no longer on YouTube. Pick another one.") }
        if error.contains("getaddrinfo") || error.contains("Failed to resolve") || error.contains("nodename nor servname") { return Problem("Can't reach YouTube. Check the internet connection.") }
        let last = error.split(separator: "\n").last.map(String.init) ?? ""
        return Problem("The download failed. " + last.replacingOccurrences(of: "ERROR: ", with: ""))
    }
}

/// Turns yt-dlp's progress lines into one percentage. A video arrives in two parts, the picture and then its sound.
final class Meter: @unchecked Sendable {
    private let video: Bool
    private var before = 0.0, sound = false  // only touched by the one task reading yt-dlp's output
    init(video: Bool) { self.video = video }
    func read(_ line: String) -> Double? {
        guard line.hasPrefix("PCT "), let value = Double(line.dropFirst(4).trimmingCharacters(in: CharacterSet(charactersIn: " %"))) else { return nil }
        if value < before { sound = true }
        before = value
        return !video ? value : sound ? 80 + value * 0.2 : value * 0.8
    }
}
