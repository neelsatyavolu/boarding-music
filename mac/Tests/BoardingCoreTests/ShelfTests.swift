import XCTest
@testable import BoardingCore

final class ShelfTests: BoardingTestCase {
    func testTheCatalogueIsComplete() throws {
        let catalogue = try Catalogue(folder: repo)
        XCTAssertEqual(Set(catalogue.airlines.map(\.code)).count, catalogue.airlines.count)
        for airline in catalogue.airlines { XCTAssertTrue(FileManager.default.fileExists(atPath: catalogue.logos.appendingPathComponent(airline.code + ".png").path), airline.name) }
        for pack in catalogue.packs { XCTAssertTrue(!pack.cover.isEmpty && pack.items.allSatisfy { $0.id.count == 11 && !$0.title.isEmpty }, pack.name) }
        XCTAssertEqual(music.packs.count + safety.packs.count, catalogue.packs.count)
    }

    func testReplacingATrack() async throws {
        let shared = try await music.get(music.tracks["BA"]!), alone = try await music.get(music.tracks["LH"]!)
        let mine = try await music.get(Track(id: "abcdefghijk", title: "Mine"))
        try music.assign(mine, to: "BA")
        try music.assign(mine, to: "LH")
        let inPack = { (t: Track) in self.music.packs.contains { $0.items.contains { $0.id == t.id } } }
        XCTAssertTrue(inPack(shared))
        XCTAssertFalse(inPack(alone))
        XCTAssertTrue(FileManager.default.fileExists(atPath: music.url(of: shared)!.path), "a replaced track that a pack uses is kept")
        XCTAssertFalse(FileManager.default.fileExists(atPath: music.url(of: alone)!.path), "one that nothing uses is removed")
        XCTAssertEqual(try makePlayer().music.tracks["LH"], mine, "choices survive a restart")
    }

    func testOneDownloadHoweverManyAsk() async throws {
        let track = music.tracks["BA"]!
        async let first = music.get(track), second = music.get(track)
        let both = try await (first, second)
        XCTAssertEqual(both.0, both.1)
        XCTAssertEqual(youTube.asked, [track.id])
    }

    func testYouTubeText() throws {
        XCTAssertEqual(YouTube.explain("ERROR: Sign in to confirm you’re not a bot"), YouTube.limited)
        XCTAssertEqual(try YouTube.query("BA music"), "ytsearch12:BA music")
        XCTAssertEqual(try YouTube.query("https://youtu.be/7UvEcfjJboE"), "https://youtu.be/7UvEcfjJboE")
        XCTAssertThrowsError(try YouTube.query("https://notyoutube.com/x"))
        let json = #"{"entries":[{"id":"a","title":"T","duration":65,"channel":"C"},{"id":"live","title":"L","duration":null}]}"#
        XCTAssertEqual(try YouTube.results(Data(json.utf8)), [Found(id: "a", title: "T", info: "1:05   C")])
        let meter = Meter(video: true)
        XCTAssertEqual(meter.read("PCT  50.0%"), 40)
        XCTAssertEqual(meter.read("PCT  10.0%"), 82)
        XCTAssertNil(meter.read("[download] x"))
        XCTAssertEqual(clock(3723), "1:02:03")
    }
}
