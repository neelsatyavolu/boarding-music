import BoardingCore
import SwiftUI

/// What is on, and everything that controls it.
struct PlayerBar: View {
    let model: Model
    @State private var width = 1240.0

    var body: some View {
        @Bindable var player = model.player
        let has = player.current != nil, running = player.playing && !player.fading
        HStack(spacing: 10) {
            Button { player.toggle() } label: { Text(running ? "Pause" : "Play").frame(width: 56) }
                .buttonStyle(GateButton(main: true)).disabled(!has)
            if player.pack != nil {
                icon("backward.end.fill", "Previous") { player.step(-1) }
                icon("forward.end.fill", "Next") { player.step(1) }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(title).font(Gate.din(18)).foregroundStyle(Gate.ink).lineLimit(1).layoutPriority(1)
                    Text(detail).font(.system(size: 13)).foregroundStyle(player.problem != nil ? Gate.danger : Gate.muted).lineLimit(1).help(detail)
                    Spacer(minLength: 0)
                    if player.duration > 0 { Text(clock(player.position) + " / " + clock(player.duration)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Gate.muted).fixedSize() }
                }
                Slider(value: Binding(get: { min(player.position, player.duration) }, set: { player.seek($0) }), in: 0...max(player.duration, 1))
                    .controlSize(.small).tint(Gate.signal).disabled(!has).accessibilityLabel("Position")
            }
            .padding(.horizontal, 10)
            if width >= 1000 { Image(systemName: "speaker.wave.2.fill").font(.system(size: 13)).foregroundStyle(Gate.muted).accessibilityHidden(true) }
            Slider(value: $player.volume, in: 0...1).controlSize(.small).tint(Gate.signal).frame(width: width >= 1000 ? 110 : 80).accessibilityLabel("Volume").help("Volume")
            Button(player.fading ? "Fading…" : "Fade out") { player.fadeOut() }.buttonStyle(GateButton()).disabled(!running)
            if player.pack == nil {
                Button(player.videoOpen ? "Change video" : "Change track") { model.change() }.buttonStyle(GateButton()).disabled(!has)
            }
        }
        .padding(.horizontal, 24)
        .frame(height: 80)
        .background(Gate.panel)
        .overlay(alignment: .top) { Gate.line.frame(height: 1) }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }

    private var title: String {
        let player = model.player
        if player.problem != nil { return "Couldn’t play that" }
        if let waiting = player.waiting, !player.playing { return waiting }
        return player.current?.name ?? "Pick an airline or a pack"
    }
    private var detail: String {
        let player = model.player
        if let problem = player.problem { return problem }
        if player.waiting != nil, !player.playing { return "Downloading. This happens once." }
        guard let cue = player.current else { return "Boarding music loops until you stop it." }
        if let waiting = player.waiting { return "Downloading \(waiting)…" }
        return (player.pack.flatMap { $0.items[player.place].id == cue.track.id ? $0 : nil }.map { "\(player.place + 1) of \($0.items.count) in \($0.name).  " } ?? "") + cue.track.title
    }
    private func icon(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }.buttonStyle(GateButton()).help(name).accessibilityLabel(name)
    }
}
