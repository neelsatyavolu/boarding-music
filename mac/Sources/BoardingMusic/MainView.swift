import BoardingCore
import SwiftUI

struct MainView: View {
    @Bindable var model: Model
    @FocusState private var searching: Bool
    @State private var barShown = true
    @State private var window: NSWindow?
    @State private var enteredForVideo = false
    @State private var hide: Task<Void, Never>?

    /// The video fills the screen and the controls come and go with the pointer.
    private var immersive: Bool { model.fullScreen && model.player.videoOpen }

    var body: some View {
        VStack(spacing: 0) {
            if !immersive { header }
            HStack(spacing: 0) {
                if model.player.videoOpen { VideoView(model: model, toggleFullScreen: toggleFullScreen) } else { BrowseView(model: model) }
                if let finder = model.finder { FinderView(model: model, finder: finder) }
            }
            .frame(maxHeight: .infinity)
            if !immersive { PlayerBar(model: model) }
        }
        .overlay(alignment: .bottom) { if immersive, barShown { PlayerBar(model: model) } }
        .background(Gate.canvas)
        .preferredColorScheme(.dark)
        .frame(minWidth: 820, minHeight: 560)
        .background(WindowReader { window = $0 })
        .onContinuousHover { _ in if immersive { showBar() } }
        .onChange(of: immersive) { _, on in
            if on { showBar() } else {
                hide?.cancel()
                NSCursor.setHiddenUntilMouseMoves(false)
                if enteredForVideo, model.fullScreen { window?.toggleFullScreen(nil) }
                enteredForVideo = false
            }
        }
        // Once something is chosen, Space should play and pause rather than type in the search field.
        .onChange(of: model.player.current) { searching = false }
        .onChange(of: model.player.waiting) { searching = false }
        .onChange(of: model.searchFocusRequests) { searching = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { if $0.object as? NSWindow === window { model.fullScreen = true } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { if $0.object as? NSWindow === window { enteredForVideo = false; model.fullScreen = false } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 28) {
                TabWords(title: "Boarding music", size: 26, open: model.kind == .music, underline: false) { model.open(.music) }
                TabWords(title: "Safety videos", size: 26, open: model.kind == .safety, underline: false) { model.open(.safety) }
                Spacer()
                GateField(prompt: "Search airlines", text: $model.words, focus: $searching) { model.pickFirst() }.frame(maxWidth: 280)
            }
            HStack(spacing: 24) {
                ForEach(Model.regions, id: \.self) { name in
                    TabWords(title: name, size: 14, open: model.region == name, underline: true) { model.region = name; model.browse() }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .overlay(alignment: .bottom) { Gate.line.frame(height: 1).offset(y: 1) }
        .onChange(of: model.words) { if !model.words.isEmpty { model.browse() } }
    }

    private func toggleFullScreen() {
        enteredForVideo = !model.fullScreen
        window?.toggleFullScreen(nil)
    }
    private func showBar() {
        barShown = true
        hide?.cancel()
        hide = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled, immersive { barShown = false; NSCursor.setHiddenUntilMouseMoves(true) }
        }
    }
}

/// Hands over the NSWindow the view is in, and takes the keyboard first so the search field doesn't: Space then plays and pauses.
private struct WindowReader: NSViewRepresentable {
    let found: (NSWindow?) -> Void
    final class Probe: NSView {
        var found: ((NSWindow?) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() { window?.initialFirstResponder = self; let window = window; DispatchQueue.main.async { self.found?(window) } }
    }
    func makeNSView(context: Context) -> Probe { let probe = Probe(); probe.found = found; return probe }
    func updateNSView(_ view: Probe, context: Context) {}
}
