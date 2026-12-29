import BoardingCore
import SwiftUI

/// The packs and airlines of the open section.
struct BrowseView: View {
    let model: Model
    @State private var width = 1240.0

    var body: some View {
        let matches = model.matches, tracks = model.shelf.tracks
        let ready = matches.filter { tracks[$0.code] != nil }, missing = matches.filter { tracks[$0.code] == nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if model.browsingAll {
                    heading("Packs")
                    LazyVGrid(columns: columns(packColumns), spacing: 18) {
                        ForEach(model.shelf.packs) { PackCard(model: model, pack: $0, narrow: width / Double(packColumns) < 420) }
                    }
                    .padding(.bottom, 12)
                }
                if !ready.isEmpty {
                    heading("Airlines")
                    airlines(ready)
                }
                if !missing.isEmpty {
                    Text(model.kind == .music ? "No music yet. Click one to find it on YouTube." : "No safety video yet. Click one to find it on YouTube.")
                        .font(.system(size: 14)).foregroundStyle(Gate.muted).padding(.top, 12)
                    airlines(missing)
                }
                if matches.isEmpty {
                    Text("No airline matches that. Try a name or a two-letter code.").font(.system(size: 14)).foregroundStyle(Gate.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .id(model.kind)
    }

    private var packColumns: Int { let count = model.shelf.packs.count; return width >= 1000 || count < 4 ? count : 2 }
    private func columns(_ count: Int) -> [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 18, alignment: .top), count: max(1, count)) }
    private func heading(_ text: String) -> some View { Text(text).font(Gate.din(18)).foregroundStyle(Gate.ink).accessibilityAddTraits(.isHeader) }
    private func airlines(_ list: [Catalogue.Airline]) -> some View {
        LazyVGrid(columns: columns(max(2, Int((width - 30) / 208))), spacing: 18) { ForEach(list) { AirlineTile(model: model, airline: $0) } }
    }
}

/// The white plate, panel and yellow outline shared by packs and airlines.
private struct Plate<Logos: View, Words: View>: View {
    let active: Bool, plateHeight: CGFloat
    let action: () -> Void
    @ViewBuilder let logos: Logos
    @ViewBuilder let words: Words
    @State private var over = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                logos.frame(maxWidth: .infinity).frame(height: plateHeight).background(.white)
                words.padding(.horizontal, 11).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(over ? Gate.hover : Gate.panel)
            .clipShape(.rect(cornerRadius: Gate.corner))
            .overlay { RoundedRectangle(cornerRadius: Gate.corner + 2).strokeBorder(active ? Gate.signal : over ? Gate.field : .clear, lineWidth: active ? 3 : 1).padding(-2) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
    }
}

private struct Logo: View {
    let image: NSImage?
    var body: some View { if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFit() } }
}

private struct PackCard: View {
    let model: Model, pack: Catalogue.Pack, narrow: Bool
    var body: some View {
        let active = model.player.isActive(pack), count = "\(pack.items.count) \(pack.kind == .music ? "tracks" : "videos")"
        Plate(active: active, plateHeight: 52) { model.player.play(pack) } logos: {
            HStack(spacing: 12) { ForEach(pack.cover, id: \.self) { Logo(image: model.logos[$0]).frame(maxWidth: .infinity) } }.padding(.horizontal, 12).padding(.vertical, 9)
        } words: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(pack.name).font(Gate.din(15)).foregroundStyle(Gate.ink).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(active ? "Playing" : count).font(Gate.din(12)).foregroundStyle(active ? Gate.signal : Gate.muted).fixedSize()
                }
                Text(pack.note).font(.system(size: 12)).foregroundStyle(Gate.muted).multilineTextAlignment(.leading).lineLimit(narrow ? 2 : 1, reservesSpace: true)
            }
        }
        .accessibilityLabel("\(pack.name), \(count)\(active ? ", playing" : "")")
    }
}

private struct AirlineTile: View {
    let model: Model, airline: Catalogue.Airline
    var body: some View {
        let player = model.player, shelf = model.shelf, track = shelf.tracks[airline.code]
        let active = player.isActive(airline.code, shelf.kind), percent = track.flatMap { shelf.progress[$0.id] }
        let note = percent.map { $0 < 1 ? "Downloading" : "\(Int($0))%" } ?? (active ? (player.playing ? "Playing" : "Paused") : "")
        Plate(active: active, plateHeight: 88) { model.pick(airline) } logos: {
            Logo(image: model.logos[airline.code]).padding(.horizontal, 20).padding(.vertical, 14).opacity(track == nil ? 0.45 : 1)
        } words: {
            HStack(alignment: .firstTextBaseline) {
                Text(airline.name).font(Gate.din(14)).foregroundStyle(track == nil ? Gate.muted : Gate.ink).lineLimit(1)
                Spacer(minLength: 6)
                Text(note).font(Gate.din(12)).monospacedDigit().foregroundStyle(percent != nil || player.playing ? Gate.signal : Gate.muted).fixedSize()
            }
        }
        .help(track.map { $0.title + ($0.file == nil ? "\nDownloads the first time you play it" : "") } ?? "Find a clip for \(airline.name)")
        .accessibilityLabel("\(airline.name), \(track == nil ? "nothing yet" : note.isEmpty ? "ready to play" : note)")
    }
}
