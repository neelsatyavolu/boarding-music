import AppKit
import BoardingCore
import Observation

/// What the window shows: the open section, the search and the panel that finds other clips.
@MainActor @Observable final class Model {
    static let regions = ["All", "Europe", "Middle East and Africa", "Americas", "Asia Pacific"]

    struct Finder {
        let airline: Catalogue.Airline, kind: Kind
        var query: String, results: [Found] = [], status = "", busy = false, choosing: String? = nil
    }

    let player: Player
    let logos: [String: NSImage]
    var kind = Kind.music
    var region = "All"
    var words = ""
    var finder: Finder?
    var searchFocusRequests = 0
    var fullScreen = false
    @ObservationIgnored private let youTube: YouTube
    @ObservationIgnored private var search = 0

    init(resources: URL, data: URL, settings: UserDefaults = .standard) throws {
        let catalogue = try Catalogue(folder: resources), youTube = YouTube(tools: data.appendingPathComponent("Tools"))
        let fetch: Fetch = { try await youTube.fetch($0, into: $1, $2, progress: $3) }
        self.youTube = youTube
        player = Player(music: try Shelf(kind: .music, catalogue: catalogue, data: data, fetch: fetch),
                        safety: try Shelf(kind: .safety, catalogue: catalogue, data: data, fetch: fetch), settings: settings)
        logos = Dictionary(uniqueKeysWithValues: catalogue.airlines.compactMap { airline in
            NSImage(contentsOf: catalogue.logos.appendingPathComponent(airline.code + ".png")).map { (airline.code, $0) }
        })
    }

    var shelf: Shelf { player.shelf(kind) }
    var browsingAll: Bool { region == "All" && words.isEmpty }

    /// Airlines that fit the region and the search, an exact code first.
    var matches: [Catalogue.Airline] {
        let words = words.trimmingCharacters(in: .whitespaces)
        let exact = { (a: Catalogue.Airline) in a.code.caseInsensitiveCompare(words) == .orderedSame }
        return shelf.airlines
            .filter { (region == "All" || $0.region == region) && (words.isEmpty || exact($0) || $0.name.localizedStandardContains(words)) }
            .sorted { exact($0) != exact($1) ? exact($0) : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func open(_ kind: Kind) {
        if kind == .music { player.closeVideo() }
        self.kind = kind
        closeFinder()
    }
    func browse() { player.closeVideo() }

    func pick(_ airline: Catalogue.Airline) {
        if shelf.tracks[airline.code] == nil { openFinder(airline, kind) } else { player.pick(airline, kind) }
    }
    func pickFirst() { if let first = matches.first(where: { shelf.tracks[$0.code] != nil }) ?? matches.first { pick(first) } }

    /// Esc: closes the topmost thing that is open.
    func back() {
        if finder != nil { closeFinder() } else if player.videoOpen { player.closeVideo() } else { words = "" }
    }

    // MARK: Finding another clip

    func change() {
        guard let cue = player.current, let airline = player.shelf(cue.kind).airlines.first(where: { $0.code == cue.code }) else { return }
        openFinder(airline, cue.kind)
    }
    func openFinder(_ airline: Catalogue.Airline, _ kind: Kind) {
        finder = Finder(airline: airline, kind: kind, query: airline.name + (kind == .music ? " boarding music" : " safety video"))
        find()
    }
    func closeFinder() { search += 1; finder = nil }

    func find() {
        guard let words = finder?.query.trimmingCharacters(in: .whitespaces), !words.isEmpty else { return }
        search += 1
        let id = search
        finder?.results = []
        finder?.choosing = nil
        finder?.busy = true
        finder?.status = "Searching YouTube…"
        Task {
            do {
                let found = try await youTube.search(words)
                guard id == search else { return }
                finder?.results = found
                finder?.status = found.isEmpty ? "Nothing found. Try different words." : "Choose one to download and play."
            } catch {
                guard id == search else { return }
                finder?.status = error.localizedDescription
            }
            finder?.busy = false
        }
    }

    func use(_ found: Found) {
        guard let target = finder else { return }
        search += 1
        let id = search, shelf = player.shelf(target.kind)
        finder?.choosing = found.id
        finder?.busy = true
        finder?.status = "Downloading \(found.title)"
        Task {
            do {
                let track = try await shelf.get(Track(id: found.id, title: found.title))
                let replacing = player.isActive(target.airline.code, target.kind) && player.pack == nil
                try shelf.assign(track, to: target.airline.code)
                // The panel may have moved on while this downloaded; only take over playback if it has not.
                if id == search { closeFinder() } else if !replacing { return }
                player.play(track, for: target.airline, target.kind)
            } catch {
                guard id == search else { return }
                finder?.status = error.localizedDescription
                finder?.choosing = nil
                finder?.busy = false
            }
        }
    }
}
