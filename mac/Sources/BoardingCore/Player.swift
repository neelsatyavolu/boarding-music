import AVFoundation
import Observation

/// Something to play: an airline's own track, or one item of a pack.
public struct Cue: Equatable, Sendable {
    public let kind: Kind, code: String, name: String, track: Track
    func with(_ track: Track) -> Cue { Cue(kind: kind, code: code, name: name, track: track) }
}

/// One player for music and video: looping, packs, fades and the last airline.
@MainActor @Observable public final class Player {
    public static let fadeOutSeconds = 8.0
    private static let packFadeSeconds = 3.0, switchSeconds = 0.5, tickSeconds = 0.05

    public let music: Shelf, safety: Shelf
    public private(set) var current: Cue?
    public private(set) var pack: Catalogue.Pack?
    public private(set) var place = 0
    public private(set) var playing = false
    public private(set) var fading = false
    public private(set) var waiting: String?
    public private(set) var problem: String?
    public private(set) var position = 0.0
    public private(set) var duration = 0.0
    public var volume: Double { didSet { settings.set(volume, forKey: "volume"); applyVolume() } }

    @ObservationIgnored public let av = AVPlayer()
    @ObservationIgnored var packSeconds = 300.0  // a pack moves on after five minutes of one track
    @ObservationIgnored private(set) var level = 1.0
    @ObservationIgnored private let settings: UserDefaults
    @ObservationIgnored private var fadeStep = 0.0
    @ObservationIgnored private var afterFade: (() -> Void)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var request = 0
    @ObservationIgnored private var watching: [NSObjectProtocol] = []
    @ObservationIgnored private var status: NSKeyValueObservation?

    public init(music: Shelf, safety: Shelf, settings: UserDefaults = .standard) {
        self.music = music
        self.safety = safety
        self.settings = settings
        volume = settings.object(forKey: "volume") as? Double ?? 0.6
        av.allowsExternalPlayback = false
        applyVolume()
        cueLast()
    }

    public func shelf(_ kind: Kind) -> Shelf { kind == .music ? music : safety }
    public var videoOpen: Bool { current?.kind == .safety }
    public func isActive(_ pack: Catalogue.Pack) -> Bool { self.pack?.name == pack.name }
    public func isActive(_ code: String, _ kind: Kind) -> Bool { current?.code == code && current?.kind == kind }

    // MARK: Choosing

    /// Plays the airline's clip, or pauses and resumes it if it is already on. The airline must have a clip.
    public func pick(_ airline: Catalogue.Airline, _ kind: Kind) {
        guard let track = shelf(kind).tracks[airline.code] else { return }
        if isActive(airline.code, kind), pack == nil { toggle(); return }
        play(track, for: airline, kind)
    }

    public func play(_ track: Track, for airline: Catalogue.Airline, _ kind: Kind) {
        pack = nil
        load(Cue(kind: kind, code: airline.code, name: airline.name, track: track))
    }

    public func play(_ chosen: Catalogue.Pack) {
        if isActive(chosen) { toggle(); return }
        pack = chosen
        place = 0
        failures = 0
        load(cue(chosen, 0))
    }

    private func cue(_ pack: Catalogue.Pack, _ index: Int) -> Cue {
        let item = pack.items[index]
        return Cue(kind: pack.kind, code: item.code, name: item.name, track: shelf(pack.kind).resolve(id: item.id, title: item.title))
    }

    public func step(_ by: Int) {
        guard let pack else { return }
        place = (place + by + pack.items.count) % pack.items.count
        load(cue(pack, place))
    }

    /// Downloads the cue if needed, then switches to it. Whatever is playing carries on until it is ready.
    private func load(_ next: Cue) {
        request += 1
        let id = request
        problem = nil
        waiting = next.track.file == nil ? next.name : nil
        Task { [weak self] in
            guard let self else { return }
            do {
                let ready = next.with(try await shelf(next.kind).get(next.track))
                guard id == request else { return }
                waiting = nil
                if playing { fade(over: Self.switchSeconds) { [weak self] in self?.start(ready) } } else { start(ready) }
            } catch {
                guard id == request else { return }
                waiting = nil
                failed(next.name + ": " + error.localizedDescription)
            }
        }
    }

    private func failed(_ message: String) {
        failures += 1
        if let pack, failures < pack.items.count { step(1); return }
        pack = nil
        if playing { pause() }
        problem = message
    }

    private func start(_ next: Cue) {
        current = next
        if next.kind == .music { settings.set(next.code, forKey: "last") }
        open(next)
        resume()
        // Fetches the pack's next clip early so there is no gap. A failure here is reported when its turn comes.
        if let pack {
            let coming = cue(pack, (place + 1) % pack.items.count)
            Task { _ = try? await shelf(coming.kind).get(coming.track) }
        }
    }

    // MARK: The media

    private func open(_ cue: Cue) {
        close()
        guard let url = shelf(cue.kind).url(of: cue.track) else { return }
        let item = AVPlayerItem(url: url)
        status = item.observe(\.status) { [weak self] item, _ in
            let state = item.status, seconds = item.duration.seconds, reason = item.error?.localizedDescription ?? ""
            Task { @MainActor in
                guard let self, self.av.currentItem === item else { return }
                if state == .readyToPlay { self.duration = seconds.isFinite ? seconds : 0 }
                if state == .failed { self.failed("\(cue.name) could not be played. \(reason)") }
            }
        }
        watching = [NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ended() }
        }]
        av.replaceCurrentItem(with: item)
    }

    private func close() {
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
        status = nil
        av.replaceCurrentItem(with: nil)
        position = 0
        duration = 0
    }

    private func resume() {
        stopFade()
        level = 1
        problem = nil
        applyVolume()
        av.play()
        playing = true
        timer?.invalidate()
        let timer = Timer(timeInterval: Self.tickSeconds, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func pause() {
        stopFade()
        av.pause()
        playing = false
        timer?.invalidate()
        timer = nil
    }

    public func toggle() {
        guard current != nil else { return }
        if playing && !fading { pause() } else { resume() }
    }

    public func seek(_ seconds: Double) {
        position = seconds
        av.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    public func fadeOut() { if playing, !fading { fade(over: Self.fadeOutSeconds) { [weak self] in self?.pause() } } }

    private func fade(over seconds: Double, then: @escaping () -> Void) {
        fading = true
        fadeStep = max(level, 0.01) * Self.tickSeconds / seconds
        afterFade = then
    }
    private func stopFade() { fading = false; fadeStep = 0; afterFade = nil }
    private func applyVolume() { av.volume = Float(volume * volume * level) }

    private func ended() {
        guard let current else { return }
        if let pack, current.kind == .music || place < pack.items.count - 1 { failures = 0; step(1); return }
        if current.kind == .safety { closeVideo(); return }
        seek(0)
        av.play()
    }

    private func tick() {
        if fading {
            level = max(0, level - fadeStep)
            applyVolume()
            if level <= 0 {
                let then = afterFade
                stopFade()
                then?()
                return
            }
        }
        let now = av.currentTime().seconds
        if now.isFinite, abs(now - position) >= 0.2 { position = now }
        if !fading, waiting == nil, pack != nil, current?.kind == .music, now >= packSeconds {
            failures = 0
            fade(over: Self.packFadeSeconds) { [weak self] in self?.step(1) }
        }
    }

    // MARK: Leaving

    /// Closes the video (and its pack) and goes back to the last music, paused.
    public func closeVideo() {
        guard videoOpen else { return }
        request += 1
        waiting = nil
        pack = nil
        pause()
        cueLast()
    }

    // The last airline, loaded and paused, so Play always does something.
    private func cueLast() {
        close()
        current = nil
        let code = settings.string(forKey: "last") ?? "BA"
        guard let airline = music.airlines.first(where: { $0.code == code }), let track = music.tracks[code], track.file != nil else { return }
        let cue = Cue(kind: .music, code: code, name: airline.name, track: track)
        current = cue
        open(cue)
    }
}
