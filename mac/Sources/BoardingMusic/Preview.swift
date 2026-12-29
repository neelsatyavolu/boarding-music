import AppKit
import BoardingCore
import SwiftUI

/// Draws the window into PNGs without showing it: `Boarding Music --preview <folder>`. Uses made-up clips from tests/ in the repository.
@MainActor enum Preview {
    static func run(into folder: URL) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task {
            do { try await draw(into: folder); exit(0) } catch { print(error); exit(1) }
        }
        app.run()
    }

    private static func draw(into folder: URL) async throws {
        let files = FileManager.default, data = files.temporaryDirectory.appendingPathComponent("BoardingMusic-preview")
        try? files.removeItem(at: data)
        defer { try? files.removeItem(at: data) }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let clips = URL(fileURLWithPath: files.currentDirectoryPath).appendingPathComponent("tests")
        let settings = UserDefaults(suiteName: "BoardingMusic-preview")!
        settings.removePersistentDomain(forName: "BoardingMusic-preview")
        for (kind, clip, ids) in [(Kind.music, "tone.m4a", ["7UvEcfjJboE", "IEmqVtHI8sc"]), (.safety, "bars.mp4", ["ssVe0FaBhUU"])] {
            let shelf = data.appendingPathComponent(kind.folder)
            try files.createDirectory(at: shelf, withIntermediateDirectories: true)
            var index: [String: Track] = [:]
            for id in ids {
                let title = ["7UvEcfjJboE": "British Airways Boarding Song/Music/Tune", "IEmqVtHI8sc": "Singapore Airlines Boarding Music"][id] ?? "British Airways | Safety Video 2024"
                index[id] = Track(id: id, title: title, file: id + "." + kind.fileExtension)
                try files.copyItem(at: clips.appendingPathComponent(clip), to: shelf.appendingPathComponent(id + "." + kind.fileExtension))
            }
            try JSONEncoder().encode(index).write(to: shelf.appendingPathComponent("library.json"))
        }
        let model = try Model(resources: Bundle.main.resourceURL!, data: data, settings: settings), player = model.player
        player.av.isMuted = true
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 820), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = NSHostingView(rootView: MainView(model: model))
        func shot(_ name: String, _ width: Double = 1240, _ height: Double = 820) async throws {
            window.setContentSize(NSSize(width: width, height: height))
            try await Task.sleep(for: .milliseconds(500))
            let view = window.contentView!.superview!
            view.layoutSubtreeIfNeeded()
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        }
        func airline(_ code: String) -> Catalogue.Airline { player.music.airlines.first { $0.code == code }! }

        try await shot("start")
        player.pick(airline("BA"), .music)
        try await shot("playing")
        try await shot("narrow", 820, 560)
        try await shot("wide", 2560, 1400)
        model.words = "air f"
        try await shot("search", 1000, 700)
        model.words = ""
        model.finder = Model.Finder(airline: airline("BA"), kind: .music, query: "British Airways boarding music",
                                    results: (1...12).map { Found(id: "\($0)", title: "Example result \($0) with a title long enough to need a second line", info: "3:0\($0 % 10)   Example channel") },
                                    status: "Choose one to download and play.")
        try await shot("finder")
        try await shot("finder-narrow", 820, 560)
        model.finder = nil
        player.play(player.music.packs[0])
        try await Task.sleep(for: .seconds(1))
        try await shot("pack")
        model.open(.safety)
        try await shot("safety", 1000, 760)
        player.pick(airline("BA"), .safety)
        try await Task.sleep(for: .seconds(1))
        try await shot("video")
        // AppKit can't draw a video layer into a bitmap, so leave the window off-screen for `screencapture -l`.
        window.setFrameOrigin(NSPoint(x: -4000, y: 0))
        window.orderBack(nil)
        try await Task.sleep(for: .milliseconds(300))
        print("window \(window.windowNumber) typing \(window.firstResponder is NSText)")
        fflush(stdout)
        try await Task.sleep(for: .seconds(3))
    }
}
