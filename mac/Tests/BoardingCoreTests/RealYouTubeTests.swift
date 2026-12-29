import AVFoundation
import XCTest
@testable import BoardingCore

/// Uses the network: installs the tools, searches, and downloads one track and one video. Runs only with BOARDING_REAL=<empty folder>.
final class RealYouTubeTests: XCTestCase {
    @MainActor func testSearchAndDownload() async throws {
        guard let path = ProcessInfo.processInfo.environment["BOARDING_REAL"] else { throw XCTSkip("set BOARDING_REAL to run") }
        let data = URL(fileURLWithPath: path), youTube = YouTube(tools: data.appendingPathComponent("Tools")), catalogue = try Catalogue(folder: repo)
        let found = try await youTube.search("British Airways boarding music")
        XCTAssertGreaterThan(found.count, 3)
        for (kind, clip) in [(Kind.music, catalogue.airlines[0].music!), (.safety, catalogue.airlines[0].safety!)] {
            let shelf = try Shelf(kind: kind, catalogue: catalogue, data: data) { try await youTube.fetch($0, into: $1, $2, progress: $3) }
            let track = try await shelf.get(Track(id: clip.id, title: clip.title)), asset = AVURLAsset(url: shelf.url(of: track)!)
            let seconds = try await asset.load(.duration).seconds, pictures = try await asset.loadTracks(withMediaType: .video)
            XCTAssertGreaterThan(seconds, 30)
            XCTAssertEqual(pictures.isEmpty, kind == .music)
            print("REAL", track.file!, clock(seconds))
        }
    }
}
