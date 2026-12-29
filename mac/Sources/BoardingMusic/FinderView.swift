import BoardingCore
import SwiftUI

/// The side panel that searches YouTube for another clip.
struct FinderView: View {
    let model: Model, finder: Model.Finder
    @FocusState private var focus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(finder.airline.name).font(Gate.din(18)).foregroundStyle(Gate.ink).lineLimit(1)
                Spacer()
                Button("Close") { model.closeFinder() }.buttonStyle(GateButton())
            }
            HStack(spacing: 8) {
                GateField(prompt: "Search YouTube or paste a link", text: Binding(get: { finder.query }, set: { model.finder?.query = $0 }), focus: $focus) { model.find() }
                Button("Search") { model.find() }.buttonStyle(GateButton())
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(finder.status).font(.system(size: 13)).foregroundStyle(Gate.muted).fixedSize(horizontal: false, vertical: true)
                if finder.busy {
                    let percent = finder.choosing.flatMap { model.player.shelf(finder.kind).progress[$0] } ?? 0
                    if percent > 0 { ProgressView(value: min(percent, 100), total: 100).tint(Gate.signal) } else { ProgressView().progressViewStyle(.linear).tint(Gate.signal) }
                }
            }
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(finder.results) { found in ResultRow(found: found, chosen: finder.choosing == found.id) { model.use(found) } } }
            }
            .disabled(finder.choosing != nil)
        }
        .padding(20)
        .frame(width: 380)
        .background(Gate.panel)
        .overlay(alignment: .leading) { Gate.line.frame(width: 1) }
    }
}

private struct ResultRow: View {
    let found: Found, chosen: Bool
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(found.title).font(.system(size: 14)).foregroundStyle(chosen ? Gate.signal : Gate.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(found.info).font(.system(size: 12)).monospacedDigit().foregroundStyle(Gate.muted).lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(over ? Gate.hover : .clear)
            .overlay(alignment: .bottom) { Gate.line.frame(height: 1) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
    }
}
