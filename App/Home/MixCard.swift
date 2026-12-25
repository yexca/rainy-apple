import RainyScreens
import SwiftUI

/// A mix on the home page. It opens the page of the mix, or plays it at once.
struct MixCard: View {
    let mix: Mix
    @Environment(Account.self) private var account
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var width = MixCard.width

    static let width = 220.0
    static let maximum = 300.0

    var body: some View {
        NavigationLink(value: Destination.mix(mix.kind)) {
            VStack(alignment: .leading, spacing: 8) {
                MixCover(covers: mix.covers, width: 240, cornerRadius: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(mix.kind.title)
                        .font(.headline)
                    period
                    if let artists {
                        artists
                            .foregroundStyle(.quiet)
                    }
                }
                .font(.subheadline)
                .lineLimit(textSize.isAccessibilitySize ? 4 : 2)
                .multilineTextAlignment(.leading)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { CollectionActions(collection: .songs(mix.tracks)) }
        .overlay(alignment: .top) {
            // As large as the cover. The button is no part of the link, so VoiceOver finds both.
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) { playButton.padding(10) }
        }
        .frame(width: min(width, Self.maximum))
    }

    /// `Fri, Oct 2 · 30 songs`.
    private var period: Text {
        let count = Text("\(mix.tracks.count) songs")
        return mix.shortPeriodText.map { Text("\($0) · \(count)") } ?? count
    }

    /// `Rain, Fog, Mist and more`.
    private var artists: Text? {
        let artists = mix.artists
        guard let first = artists.first else { return nil }
        let names = artists.prefix(3).dropFirst().reduce(first) { String(localized: "\($0), \($1)") }
        return artists.count > 3 ? Text("\(names) and more") : Text(names)
    }

    private var playButton: some View {
        Button(String(localized: mix.kind.playTitle), systemImage: "play.fill") {
            account.play(mix.tracks, shuffled: false)
        }
        .labelStyle(.iconOnly)
        .font(.title3)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .inBar()
        .controlSize(.large)
    }
}

/// The shape of a card whose mix is on its way.
struct MixCardPlaceholder: View {
    @ScaledMetric(relativeTo: .subheadline) private var width = MixCard.width

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 12)
                .aspectRatio(1, contentMode: .fit)
            // As high as the text will be.
            Text(verbatim: "1\n2\n3\n4")
                .font(.subheadline)
                .hidden()
                .overlay(alignment: .topLeading) { Capsule().frame(width: 100, height: 10).padding(.top, 4) }
        }
        .frame(width: min(width, MixCard.maximum))
        .foregroundStyle(.fill.tertiary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
        .appearsLate()
    }
}
