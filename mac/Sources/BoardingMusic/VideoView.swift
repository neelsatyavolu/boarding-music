import AVFoundation
import BoardingCore
import SwiftUI

/// The open safety video, with its title above it unless it fills the screen.
struct VideoView: View {
    let model: Model
    let toggleFullScreen: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if !model.fullScreen {
                HStack(spacing: 10) {
                    Text(model.player.current?.name ?? "").font(Gate.din(18)).foregroundStyle(Gate.ink)
                    Spacer()
                    Button("Full screen", action: toggleFullScreen).buttonStyle(GateButton())
                    Button("Close video") { model.player.closeVideo() }.buttonStyle(GateButton())
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
            }
            Picture(player: model.player.av).onTapGesture(count: 2, perform: toggleFullScreen).accessibilityLabel("Safety video")
        }
        .background(model.fullScreen ? .black : Gate.canvas)
        .ignoresSafeArea(edges: model.fullScreen ? .all : [])
    }
}

private struct Picture: NSViewRepresentable {
    let player: AVPlayer
    final class LayerView: NSView {
        init(player: AVPlayer) {
            super.init(frame: .zero)
            layer = AVPlayerLayer(player: player)
            wantsLayer = true
        }
        required init?(coder: NSCoder) { fatalError("not used") }
    }
    func makeNSView(context: Context) -> LayerView { LayerView(player: player) }
    func updateNSView(_ view: LayerView, context: Context) {}
}
