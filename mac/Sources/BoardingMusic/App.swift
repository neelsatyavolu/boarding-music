import AppKit
import BoardingCore
import MediaPlayer
import Sparkle
import SwiftUI

@main enum Launcher {
    @MainActor static func main() {
        let arguments = CommandLine.arguments
        if arguments.count == 3, arguments[1] == "--preview" { Preview.run(into: URL(fileURLWithPath: arguments[2])) } else { BoardingMusicApp.main() }
    }
}

struct BoardingMusicApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    private let model: Model
    private let updater = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    init() {
        do {
            model = try Model(resources: Bundle.main.resourceURL!, data: URL.applicationSupportDirectory.appendingPathComponent("Boarding Music"))
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Boarding Music couldn’t open its library"
            alert.runModal()
            exit(1)
        }
        Keys.install(model)
    }

    var body: some Scene {
        Window("Boarding Music", id: "main") { MainView(model: model) }
            .defaultSize(width: 1240, height: 820)
            .windowStyle(.hiddenTitleBar)
            .commands {
                CommandGroup(after: .appInfo) { CheckForUpdates(updater: updater.updater) }
                CommandGroup(after: .textEditing) { Button("Find Airline") { model.searchFocusRequests += 1 }.keyboardShortcut("f") }
                CommandMenu("Playback") {
                    Button(model.player.playing ? "Pause" : "Play") { model.player.toggle() }.disabled(model.player.current == nil)
                    Button("Fade Out") { model.player.fadeOut() }.disabled(!model.player.playing)
                    Divider()
                    Button("Next in Pack") { model.player.step(1) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option]).disabled(model.player.pack == nil)
                    Button("Previous in Pack") { model.player.step(-1) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option]).disabled(model.player.pack == nil)
                }
            }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

private struct CheckForUpdates: View {
    let updater: SPUUpdater
    @State private var ready = false
    var body: some View {
        Button("Check for Updates…") { updater.checkForUpdates() }
            .disabled(!ready)
            .onReceive(updater.publisher(for: \.canCheckForUpdates)) { ready = $0 }
    }
}

/// Space and Esc in the window, and the keyboard's media keys.
@MainActor enum Keys {
    static func install(_ model: Model) {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return event }
            let key = event.keyCode
            return MainActor.assumeIsolated { handle(key, model) } ? nil : event
        }
        let keys = MPRemoteCommandCenter.shared(), player = model.player
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor () -> Void) {
            command.addTarget { _ in Task { @MainActor in action() }; return .success }
        }
        on(keys.togglePlayPauseCommand) { player.toggle() }
        on(keys.playCommand) { if !player.playing { player.toggle() } }
        on(keys.pauseCommand) { player.pause() }
        on(keys.nextTrackCommand) { player.step(1) }
        on(keys.previousTrackCommand) { player.step(-1) }
        publish(player)
    }

    /// True if the key was used.
    private static func handle(_ key: UInt16, _ model: Model) -> Bool {
        guard let window = NSApp.keyWindow, window.identifier?.rawValue.hasPrefix("main") == true else { return false }
        switch key {
        case 49 where !(window.firstResponder is NSText) && !NSApp.isFullKeyboardAccessEnabled: model.player.toggle()
        case 53 where model.fullScreen && model.finder == nil: window.toggleFullScreen(nil)
        case 53: model.back()
        default: return false
        }
        return true
    }

    /// Tells macOS what is on, which is also what makes the media keys come here.
    private static func publish(_ player: Player) {
        withObservationTracking {
            let centre = MPNowPlayingInfoCenter.default()
            centre.nowPlayingInfo = player.current.map { [MPMediaItemPropertyTitle: $0.track.title, MPMediaItemPropertyArtist: $0.name, MPMediaItemPropertyPlaybackDuration: player.duration,
                                                          MPNowPlayingInfoPropertyElapsedPlaybackTime: player.av.currentTime().seconds, MPNowPlayingInfoPropertyPlaybackRate: player.playing ? 1.0 : 0.0] }
            centre.playbackState = player.playing ? .playing : player.current == nil ? .stopped : .paused
        } onChange: { Task { @MainActor in publish(player) } }
    }
}
