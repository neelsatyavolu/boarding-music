import XCTest
@testable import BoardingCore

final class PlayerTests: BoardingTestCase {
    func testAirlines() async {
        XCTAssertNil(player.current, "a fresh install starts with nothing loaded")
        let ba = music.tracks["BA"]!.id
        youTube.slow(ba, 0.4)
        player.pick(airline("BA"), .music)
        XCTAssertEqual(player.waiting, "British Airways")
        await wait(2, "the first click shows its download") { music.progress[ba] == 40 }
        await waitFor("BA", "and then plays it")
        player.pick(airline("LH"), .music)
        await waitFor("LH", "clicking another airline switches")
        player.pick(airline("BA"), .music)
        await waitFor("BA", "and back")
        XCTAssertEqual(youTube.asked.filter { $0 == ba }.count, 1, "a saved track is not downloaded again")
        player.toggle()
        XCTAssertFalse(player.playing)
        player.pick(airline("BA"), .music)
        XCTAssertTrue(player.playing, "clicking the paused airline resumes it")
    }

    func testAnAirlineLoops() async {
        player.pick(airline("BA"), .music)
        await waitFor("BA", "plays")
        await wait(3, "length is known") { player.duration > 5 }
        player.seek(player.duration - 0.6)
        await wait(3, "seeks") { player.av.currentTime().seconds > 5 }
        await wait(5, "starts over") { player.playing && player.av.currentTime().seconds > 0.2 && player.av.currentTime().seconds < 4 }
        XCTAssertEqual(player.current?.code, "BA")
    }

    func testFadeOut() async {
        player.pick(airline("BA"), .music)
        await waitFor("BA", "plays")
        player.fadeOut()
        XCTAssertTrue(player.fading)
        await wait(12, "fade out ends paused") { !player.playing }
        XCTAssertEqual(player.av.volume, 0)
        player.toggle()
        XCTAssertEqual(player.level, 1, "play after a fade is back at full level")
    }

    func testFailedDownloadSaysWhy() async {
        let id = music.tracks["QF"]!.id
        youTube.fail(id)
        player.pick(airline("QF"), .music)
        await wait(3, "says why") { player.problem == "Qantas: no such video" }
        XCTAssertNil(music.progress[id])
        XCTAssertNil(player.waiting)
    }

    func testTheLastClickWins() async {
        youTube.slow(music.tracks["KL"]!.id, 0.5)
        player.pick(airline("KL"), .music)
        player.pick(airline("AF"), .music)
        await waitFor("AF", "the last click wins")
        await wait(3, "the slower download is kept") { music.tracks["KL"]?.file != nil }
        XCTAssertTrue(on("AF"), "but does not take over")
    }

    func testPacks() async {
        let pack = music.packs[0], code = { (i: Int) in pack.items[i].code }
        youTube.fail(pack.items[3].id)
        player.play(pack)
        await waitFor(code(0), "a pack starts with its first track")
        XCTAssertTrue(player.isActive(pack))
        player.step(1)
        await waitFor(code(1), "next")
        player.step(-1)
        await waitFor(code(0), "previous")
        player.step(-1)
        await waitFor(code(pack.items.count - 1), "previous from the first wraps to the last")
        await wait(3, "length is known") { player.duration > 5 }
        player.seek(player.duration - 0.4)
        await waitFor(code(0), "moves on when a track ends")
        player.packSeconds = 0.5
        await wait(8, "a long track fades into the next one") { player.place == 1 }
        player.packSeconds = 300
        await waitFor(code(1), "and plays it")
        player.step(1)
        await waitFor(code(2), "third")
        player.step(1)
        await waitFor(code(4), "a clip that fails is skipped")
        player.pick(airline("LH"), .music)
        await waitFor("LH", "picking an airline leaves the pack")
        XCTAssertNil(player.pack)
    }

    func testAPackThatNeverWorksStops() async {
        let pack = music.packs[0]
        pack.items.forEach { youTube.fail($0.id) }
        player.play(pack)
        await wait(5, "gives up") { player.problem != nil }
        XCTAssertNil(player.pack)
        XCTAssertFalse(player.playing)
    }

    func testVideos() async {
        player.pick(airline("LH"), .music)
        await waitFor("LH", "music plays")
        player.pick(airline("BA"), .safety)
        await waitFor("BA", "a safety video plays")
        XCTAssertTrue(player.videoOpen)
        await wait(3, "it has a picture") { player.av.currentItem?.presentationSize.width == 320 }
        await wait(3, "length is known") { player.duration > 1 }
        player.seek(player.duration - 0.4)
        await wait(5, "closes when it ends") { !player.videoOpen }
        XCTAssertFalse(player.playing)
        XCTAssertEqual(player.current?.code, "LH", "with the last music ready")
        let pack = safety.packs[0]
        player.play(pack)
        await wait(5, "a video pack plays") { player.videoOpen && player.playing && !player.fading }
        player.step(1)
        await wait(5, "and moves on") { player.current?.name == pack.items[1].name && player.playing && !player.fading }
        player.closeVideo()
        XCTAssertNil(player.pack)
        XCTAssertFalse(player.videoOpen)
    }

    func testClosingAVideoCancelsWhatWasComing() async {
        let pack = safety.packs[0]
        player.play(pack)
        await wait(5, "plays") { player.videoOpen && !player.fading }
        youTube.slow(pack.items[2].id, 0.4)
        player.step(2)
        player.closeVideo()
        try? await Task.sleep(for: .seconds(0.8))
        XCTAssertFalse(player.playing)
        XCTAssertFalse(player.videoOpen)
    }

    func testSettingsSurviveARestart() async throws {
        player.volume = 0.25
        player.pick(airline("KL"), .music)
        await waitFor("KL", "plays")
        player.pause()
        let again = try makePlayer()
        XCTAssertEqual(again.volume, 0.25)
        XCTAssertEqual(again.current?.code, "KL")
        XCTAssertFalse(again.playing)
    }
}
