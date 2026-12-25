import RainyModel
import RainyScreens
import SwiftUI

/// Tapping a station plays it, and pauses it when it plays.
struct StationRow: View {
    let station: RadioStation
    @Environment(Account.self) private var account
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var artWidth = 48

    #if os(iOS)
    private static let menuSize = 44.0
    #else
    private static let menuSize = 36.0
    #endif

    private var isCurrent: Bool { account.isCurrent(station) }

    /// The one the player is at can always be paused.
    private var canPlay: Bool { account.player.hasNetwork || isCurrent }

    var body: some View {
        HStack(spacing: 12) {
            Button { account.toggle(station) } label: {
                HStack(spacing: 12) {
                    StationArt(station: station, cornerRadius: 8, showsSymbol: !isCurrent)
                        .overlay {
                            if isCurrent {
                                RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.45))
                                PlayingSymbol(isPlaying: account.player.isPlaying)
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: min(artWidth, 76))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(station.name)
                            .font(.body)
                            .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                        Text(station.host ?? String(localized: "Live radio"))
                            .font(.subheadline)
                            .foregroundStyle(.quiet)
                    }
                    .lineLimit(textSize.isAccessibilitySize ? 3 : 1)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!canPlay)
            .opacity(canPlay ? 1 : 0.4)
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            if let homepage = station.homepage {
                Menu("More", systemImage: "ellipsis") { StationActions(homepage: homepage) }
                    .menuStyle(.button)
                    .buttonStyle(.icon(size: Self.menuSize, isQuiet: true))
                    .menuIndicator(.hidden)
            }
        }
        .listRowInsets(.vertical, 6)
        .contextMenu {
            if let homepage = station.homepage { StationActions(homepage: homepage) }
        }
    }
}

private struct StationActions: View {
    let homepage: URL
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Open Homepage", systemImage: "safari") { openURL(homepage) }
    }
}
