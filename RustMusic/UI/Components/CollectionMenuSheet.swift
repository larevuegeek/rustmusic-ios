import SwiftUI

/// Le menu d'une liste de titres (album, artiste, playlist, mix), en feuille du bas : en tête son
/// image `art` (56 pt), son nom et `subtitle` ; puis, si `queue`, « Lire ensuite » et « Ajouter
/// à la file d'attente » (précédés de « Lire » avec `playRow`), et enfin les groupes propres à
/// la liste (`content`, des `Grouped` espacés de 12 pt). `nextToast` et `queueToast` : ce qu'on
/// annonce après ces deux actions.
///
/// ```swift
/// .sheet(isPresented: $menu) {
///     CollectionMenuSheet(title: album.title, subtitle: "…", tracks: tracks,
///                         nextToast: "L'album sera lu ensuite", queueToast: "Album ajouté à la file d'attente",
///                         art: { Artwork(album.cover, seed: album.title, shape: .rounded(8)) }) {
///         Grouped { MenuRow("Ajouter à une playlist…", icon: Glyphs.addToPlaylist) { picking = true } }
///     }
/// }
/// ```
struct CollectionMenuSheet<Art: View, Content: View>: View {
    var title: String
    var subtitle: String
    var tracks: [Track]
    var nextToast: String
    var queueToast = String(localized: "Ajouté à la file d'attente")
    var queue = true
    var playRow = false
    var oneLineSubtitle = false
    @ViewBuilder var art: Art
    @ViewBuilder var content: Content

    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.dismiss) private var dismiss

    init(
        title: String, subtitle: String, tracks: [Track], nextToast: String,
        queueToast: String = String(localized: "Ajouté à la file d'attente"), queue: Bool = true, playRow: Bool = false,
        oneLineSubtitle: Bool = false, @ViewBuilder art: () -> Art, @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.tracks = tracks
        self.nextToast = nextToast
        self.queueToast = queueToast
        self.queue = queue
        self.playRow = playRow
        self.oneLineSubtitle = oneLineSubtitle
        self.art = art()
        self.content = content()
    }

    var body: some View {
        RmSheet {
            VStack(alignment: .leading, spacing: 0) {
                SheetHeader(title: title, subtitle: subtitle, oneLineSubtitle: oneLineSubtitle) { art }
                if queue {
                    Grouped {
                        if playRow {
                            MenuRow(String(localized: "Lire", comment: "Action : lancer la lecture"), icon: Glyphs.play) {
                                player.play(tracks)
                                dismiss()
                            }
                            Separator(start: 52)
                        }
                        MenuRow(String(localized: "Lire ensuite"), icon: Glyphs.playNext) {
                            player.playNext(tracks)
                            dismiss()
                            nav.show(nextToast)
                        }
                        Separator(start: 52)
                        MenuRow(String(localized: "Ajouter à la file d'attente"), icon: Glyphs.addToQueue) {
                            player.addToQueue(tracks)
                            dismiss()
                            nav.show(queueToast)
                        }
                    }
                    .padding(.bottom, 12)
                }
                VStack(spacing: 12) { content }
            }
            .padding(.bottom, 16)
        }
    }
}

extension CollectionMenuSheet where Content == EmptyView {
    init(
        title: String, subtitle: String, tracks: [Track], nextToast: String,
        queueToast: String = String(localized: "Ajouté à la file d'attente"), queue: Bool = true, playRow: Bool = false,
        oneLineSubtitle: Bool = false, @ViewBuilder art: () -> Art
    ) {
        self.init(
            title: title, subtitle: subtitle, tracks: tracks, nextToast: nextToast, queueToast: queueToast,
            queue: queue, playRow: playRow, oneLineSubtitle: oneLineSubtitle, art: art, content: { EmptyView() }
        )
    }
}
