import CryptoKit
import Foundation

/// A problem worded for the person using the app.
public struct Problem: LocalizedError, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// The command line programs that fetch clips. Each comes from its own release page on first use and is checked against its checksum.
actor Tools {
    private static let ytDlpRelease = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/"
    #if arch(arm64)
    private static let ffmpegSource = ("https://github.com/eugeneware/ffmpeg-static/releases/download/b6.1.1/ffmpeg-darwin-arm64.gz", "8923876afa8db5585022d7860ec7e589af192f441c56793971276d450ed3bbfa")
    private static let denoSource = ("https://github.com/denoland/deno/releases/download/v2.9.10/deno-aarch64-apple-darwin.zip", "ca251cc3a3e5372d6e3e45fe897f618b85b810996d23397d5c07c2581e7d0b85")
    #else
    private static let ffmpegSource = ("https://github.com/eugeneware/ffmpeg-static/releases/download/b6.1.1/ffmpeg-darwin-x64.gz", "929b375c1182d956c51f7ac25e0b2b0411fb01f6f407aa15c9758efeb4242106")
    private static let denoSource = ("https://github.com/denoland/deno/releases/download/v2.9.10/deno-x86_64-apple-darwin.zip", "23cf3f22b41bed39eb3b417f75420125241a6813f82d2e13c582b3d7da54f26c")
    #endif

    let folder: URL
    nonisolated var ytDlp: URL { folder.appendingPathComponent("yt-dlp/yt-dlp_macos") }
    nonisolated var ffmpeg: URL { folder.appendingPathComponent("ffmpeg") }
    nonisolated var deno: URL { folder.appendingPathComponent("deno/deno") }
    private var setup: Task<Void, Error>?

    init(folder: URL) { self.folder = folder }

    func ready() async throws {
        if let setup { return try await setup.value }
        let task = Task { try await install() }
        setup = task
        do { try await task.value } catch { setup = nil; throw error }
    }

    /// True when yt-dlp was fetched long enough ago that a newer one may fix a failure.
    func ytDlpIsStale() -> Bool {
        let date = try? FileManager.default.attributesOfItem(atPath: ytDlp.deletingLastPathComponent().path)[.modificationDate] as? Date
        return Date().timeIntervalSince(date ?? .distantPast) > 3 * 86400
    }

    private func install() async throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        if !files.fileExists(atPath: ytDlp.path) { try await updateYtDlp() }
        if !files.fileExists(atPath: ffmpeg.path) { try await fetch(Self.ffmpegSource.0, hash: Self.ffmpegSource.1, to: ffmpeg) }
        if !files.fileExists(atPath: deno.path) { try await fetch(Self.denoSource.0, hash: Self.denoSource.1, to: deno.deletingLastPathComponent()) }
    }

    func updateYtDlp() async throws {
        let archive = "yt-dlp_macos.zip"
        let (data, _) = try await URLSession.shared.data(from: URL(string: Self.ytDlpRelease + "SHA2-256SUMS")!)
        guard let line = String(decoding: data, as: UTF8.self).split(separator: "\n").first(where: { $0.hasSuffix("  " + archive) }) else {
            throw Problem("yt-dlp's release page has no Mac version right now. Try again later.")
        }
        try await fetch(Self.ytDlpRelease + archive, hash: String(line.prefix(64)), to: ytDlp.deletingLastPathComponent())
    }

    /// Downloads, checks and unpacks: a .gz becomes the file itself, a .zip becomes the folder.
    private func fetch(_ address: String, hash: String, to target: URL) async throws {
        let files = FileManager.default
        let (part, response) = try await URLSession.shared.download(from: URL(string: address)!)
        defer { try? files.removeItem(at: part) }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              SHA256.hash(data: try Data(contentsOf: part, options: .mappedIfSafe)).map({ String(format: "%02x", $0) }).joined() == hash else {
            throw Problem("\(target.lastPathComponent) did not match its published checksum, so it was not used.")
        }
        let fresh = folder.appendingPathComponent(".new-" + target.lastPathComponent)
        try? files.removeItem(at: fresh)
        if address.hasSuffix(".gz") {
            _ = files.createFile(atPath: fresh.path, contents: nil, attributes: [.posixPermissions: 0o755])
            try await run(URL(fileURLWithPath: "/usr/bin/gunzip"), ["-c", part.path], into: fresh)
        } else {
            try await run(URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", part.path, fresh.path])
            try files.setAttributes([.modificationDate: Date()], ofItemAtPath: fresh.path)
        }
        if files.fileExists(atPath: target.path) { try files.removeItem(at: target) }
        try files.moveItem(at: fresh, to: target)
    }
}

/// Runs a program to its end and returns what it printed. `onLine` sees each line as it comes; `into` sends the output to a file instead.
@discardableResult
func run(_ program: URL, _ arguments: [String], into file: URL? = nil, onLine: (@Sendable (String) -> Void)? = nil) async throws -> String {
    let process = Process(), output = Pipe(), errors = Pipe()
    process.executableURL = program
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardError = errors
    let sink = try file.map { try FileHandle(forWritingTo: $0) }
    process.standardOutput = sink ?? output
    let ended = AsyncStream<Void> { stream in process.terminationHandler = { _ in stream.finish() } }
    try process.run()
    async let complaint = Task.detached { errors.fileHandleForReading.readDataToEndOfFile() }.value
    var lines: [String] = []
    if sink == nil {
        for try await line in output.fileHandleForReading.bytes.lines { lines.append(line); onLine?(line) }
    }
    let message = String(decoding: await complaint, as: UTF8.self)
    for await _ in ended {}
    try sink?.close()
    guard process.terminationStatus == 0 else { throw YouTube.explain(message) }
    return lines.joined(separator: "\n")
}
