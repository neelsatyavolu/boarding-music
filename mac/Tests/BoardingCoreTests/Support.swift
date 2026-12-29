import XCTest
@testable import BoardingCore

let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// Stands in for YouTube: copies a made-up clip after a short wait.
final class FakeYouTube: @unchecked Sendable {
    private let lock = NSLock()
    private var log: [String] = [], failing: Set<String> = [], waits: [String: Double] = [:]
    var asked: [String] { lock.withLock { log } }
    func fail(_ id: String) { lock.withLock { _ = failing.insert(id) } }
    func slow(_ id: String, _ seconds: Double) { lock.withLock { waits[id] = seconds } }

    @Sendable func fetch(_ kind: Kind, _ folder: URL, _ track: Track, _ progress: @Sendable (Double) -> Void) async throws -> String {
        let (wait, bad) = lock.withLock { log.append(track.id); return (waits[track.id] ?? 0.03, failing.contains(track.id)) }
        progress(40)
        try await Task.sleep(for: .seconds(wait))
        if bad { throw Problem("no such video") }
        let name = track.id + "." + kind.fileExtension
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        try FileManager.default.copyItem(at: repo.appendingPathComponent(kind == .music ? "tests/tone.m4a" : "tests/bars.mp4"), to: folder.appendingPathComponent(name))
        return name
    }
}

@MainActor class BoardingTestCase: XCTestCase {
    var data: URL!, youTube: FakeYouTube!, settings: UserDefaults!, player: Player!
    var music: Shelf { player.music }
    var safety: Shelf { player.safety }

    override func setUp() async throws {
        data = FileManager.default.temporaryDirectory.appendingPathComponent("BoardingMusic-" + UUID().uuidString)
        youTube = FakeYouTube()
        settings = UserDefaults(suiteName: data.lastPathComponent)
        player = try makePlayer()
    }
    override func tearDown() async throws {
        player.pause()
        settings.removePersistentDomain(forName: data.lastPathComponent)
        try? FileManager.default.removeItem(at: data)
    }
    func makePlayer() throws -> Player {
        let catalogue = try Catalogue(folder: repo), fetch = youTube.fetch
        let player = Player(music: try Shelf(kind: .music, catalogue: catalogue, data: data, fetch: fetch),
                            safety: try Shelf(kind: .safety, catalogue: catalogue, data: data, fetch: fetch), settings: settings)
        player.av.isMuted = true
        return player
    }

    func airline(_ code: String) -> Catalogue.Airline { music.airlines.first { $0.code == code }! }
    func wait(_ seconds: Double = 8, _ what: String, file: StaticString = #filePath, line: UInt = #line, until done: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done(), what, file: file, line: line)
    }
    func on(_ code: String) -> Bool { player.playing && !player.fading && player.current?.code == code && player.av.currentTime().seconds > 0.1 }
    func waitFor(_ code: String, _ what: String, file: StaticString = #filePath, line: UInt = #line) async {
        await wait(8, what, file: file, line: line) { on(code) }
    }
}
