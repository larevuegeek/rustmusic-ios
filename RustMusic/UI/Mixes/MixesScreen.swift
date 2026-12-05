import SwiftUI

/// Lance un mix (son tirage gardé, s'il existe).
func playMix(_ mix: Mix, repository: Repository, player: Player, nav: Navigator) async {
    do {
        let tracks = try await repository.mix(kind: mix.kind, genre: mix.genre, decade: mix.decade, playlist: mix.playlist)
        if tracks.isEmpty { nav.show(String(localized: "Ce mix est vide pour l'instant")) } else { player.play(tracks) }
    } catch {
        if !error.isCancellation { nav.show(error.readable) }
    }
}

nonisolated extension Playlist {
    /// Un de vos mix, en tuile.
    func toMix() -> Mix {
        Mix(kind: "perso", title: name, subtitle: String(localized: "Tiré chaque jour parmi \(trackCount) titres", comment: "Sous-titre d'un de vos mix ; %lld : le nombre de titres qui suivent ses ingrédients"),
            tag: String(localized: "VOTRE MIX", comment: "Étiquette en capitales d'un mix créé par l'utilisateur"), hue: hueOf(name), playlist: id)
    }
}

/// Les sections de l'onglet Mix.
nonisolated struct MixesPage: Sendable {
    var forYou: [Mix]
    var shuffle: Mix?
    var yours: [Mix]
    var genres: [Mix]
    var decades: [Mix]

    /// Les mix du jour, les deux fixes et vos mix rangés comme sur le bureau. L'onglet dit
    /// « QUALITÉ STUDIO » là où l'accueil dit « 24 BIT + ».
    init(genres: [GenreMix], albums: [Album], customs: [Playlist]) {
        let byGenre = genreMixes(genres: genres, albums: albums)
        let daily = dailyGenreMixes(byGenre).map { m -> Mix in var m = m; m.tag = String(localized: "MIX DU JOUR", comment: "Étiquette en capitales d'un mix renouvelé chaque jour"); return m }
        var hiRes = fixedMixes[1]
        hiRes.tag = String(localized: "QUALITÉ STUDIO", comment: "Étiquette en capitales du mix Hi-Res (24 bits et plus)")
        forYou = daily + [fixedMixes[0], hiRes]
        shuffle = fixedMixes[2]
        yours = customs.map { $0.toMix() }
        self.genres = byGenre.filter { g in !daily.contains { $0.genre == g.genre } }
        decades = decadeMixes(albums: albums)
    }

    /// La même page, rangée hors du fil principal : les mix de genre et de décennie parcourent
    /// toute la bibliothèque (des milliers d'albums).
    @concurrent
    static func build(genres: [GenreMix], albums: [Album], customs: [Playlist]) async -> MixesPage {
        MixesPage(genres: genres, albums: albums, customs: customs)
    }
}

/// Le mix dont le menu est ouvert, avec son tirage.
private struct MixMenuTarget: Identifiable {
    var mix: Mix
    var tracks: [Track]
    var id: String { mix.key }
}

/// Onglet Mix, comme sur le bureau : pour vous (renouvelés chaque jour), par genre, par décennie.
struct MixesScreen: View {
    @Environment(Repository.self) private var repository
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.profil) private var profil
    @Environment(\.palette) private var rm

    @State private var page = Loader<MixesPage>()
    /// Chaque « Nouveaux tirages » fait relire toutes les tuiles.
    @State private var round = 0
    /// Le tirage de chaque mix (`Mix.key`), tel que montré sur sa tuile et lu par son bouton.
    @State private var draws: [String: MixDraw] = [:]
    @State private var menuFor: MixMenuTarget?

    var body: some View {
        RootScaffold(String(localized: "Mix", comment: "Titre de l'onglet des mix (sélections musicales)"), onRefresh: { await page.refresh() }) {
            LoadView(page) { page in
                section(
                    String(localized: "Pour vous", comment: "Section des mix proposés à l'utilisateur"),
                    String(localized: "Deux genres du jour, vos oubliés et le meilleur son"), page.forYou, extra: page.shuffle
                )
                MixSectionHeader(title: String(localized: "Vos mix"), description: String(localized: "Tirés chaque jour dans vos ingrédients"))
                if !page.yours.isEmpty { grid(page.yours) }
                CreateMixBanner { nav.open(.mixEditor(id: nil)) }
                    .padding(.horizontal, 20)
                    .padding(.top, page.yours.isEmpty ? 0 : 7)
                section(String(localized: "Par genre"), String(localized: "Les genres de votre bibliothèque qui réunissent plusieurs artistes"), page.genres)
                section(String(localized: "Au fil des décennies"), String(localized: "Un mix par époque, tiré de vos albums"), page.decades)
            }
        }
        .navigationSubtitle("Renouvelés chaque jour")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouveaux tirages", systemImage: "arrow.clockwise") {
                    repository.forgetMixes()
                    draws.removeAll()
                    round += 1
                    nav.show(String(localized: "Nouveaux tirages", comment: "Message : tous les mix ont été tirés à nouveau"))
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ProfileToolbarItem(profil: profil) { nav.open(.settings) }
        }
        // Un mix créé, modifié ou supprimé relit la page
        .load(page, version: repository.playlistsVersion) {
            async let customs = (try? await repository.customMixes()) ?? []
            async let genres = repository.mixGenres()
            let albums = (try? await repository.albums()) ?? []
            return await MixesPage.build(genres: await genres, albums: albums, customs: await customs)
        }
        // À chaque retour sur l'onglet et à chaque changement de playlists : vos mix modifiés
        // entre-temps ont un nouveau tirage
        .task(id: repository.playlistsVersion) { await redrawYours() }
        .sheet(item: $menuFor) { target in
            let mix = target.mix
            MixMenuSheet(
                title: mix.title, tag: mix.tag, tracks: target.tracks,
                onRedraw: {
                    do {
                        let tracks = try await repository.mix(kind: mix.kind, genre: mix.genre, decade: mix.decade, fresh: true, playlist: mix.playlist)
                        draws[mix.key] = MixDraw(tracks)
                        nav.show(String(localized: "Nouveau tirage pour « \(mix.title) »", comment: "Message : le mix %@ a été tiré à nouveau"))
                    } catch {
                        if !error.isCancellation { nav.show(error.readable) }
                    }
                },
                onEdit: mix.playlist.map { id in { nav.open(.mixEditor(id: id)) } },
                onDelete: mix.playlist.map { id in
                    {
                        try await repository.deletePlaylist(id)
                        draws[mix.key] = nil
                        nav.show(String(localized: "Mix supprimé"))
                    }
                }
            )
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ description: String, _ mixes: [Mix], extra: Mix? = nil) -> some View {
        if !mixes.isEmpty {
            MixSectionHeader(title: title, description: description)
            grid(mixes)
            if let extra {
                cell(extra, wide: true)
                    .padding(.horizontal, 20)
                    .padding(.top, 7)
            }
        }
    }

    private func grid(_ mixes: [Mix]) -> some View {
        MixGrid(mixes: mixes) { cell($0, wide: false) }
    }

    /// Une tuile ou un bandeau, qui tire son mix à l'apparition (une fois par tirage).
    private func cell(_ mix: Mix, wide: Bool) -> some View {
        MixCell(
            mix: mix, wide: wide, draw: draws[mix.key], round: round,
            onDraw: { draws[mix.key] = $0 },
            onPlay: { play(mix) },
            onMenu: { menuFor = MixMenuTarget(mix: mix, tracks: draws[mix.key]?.tracks ?? []) },
            onOpen: { nav.open(.mix(mix.route)) }
        )
    }

    private func play(_ mix: Mix) {
        if let draw = draws[mix.key]?.tracks, !draw.isEmpty {
            player.play(draw)
        } else {
            Task { await playMix(mix, repository: repository, player: player, nav: nav) }
        }
    }

    /// Un de vos mix modifié dans l'éditeur : le dépôt a oublié son tirage, mais la tuile garderait
    /// l'ancien (et le bouton le lirait). On relit le tirage de vos mix déjà tirés, sans vider
    /// les tuiles ; le dépôt rend aussitôt ceux qui n'ont pas changé.
    private func redrawYours() async {
        let started = round
        for mix in page.value?.yours ?? [] where draws[mix.key] != nil {
            guard let tracks = try? await repository.mix(kind: mix.kind, playlist: mix.playlist) else { continue }
            // « Nouveaux tirages » entre-temps : les tuiles retirent d'elles-mêmes
            guard !Task.isCancelled, round == started else { return }
            draws[mix.key] = MixDraw(tracks)
        }
    }
}

/// Ce qui relance le tirage d'une tuile : un nouveau tour, ou un tirage oublié.
private struct DrawRequest: Hashable {
    var round: Int
    var missing: Bool
}

private struct MixCell: View {
    var mix: Mix
    var wide: Bool
    var draw: MixDraw?
    var round: Int
    var onDraw: (MixDraw) -> Void
    var onPlay: () -> Void
    var onMenu: () -> Void
    var onOpen: () -> Void
    @Environment(Repository.self) private var repository

    var body: some View {
        Group {
            if wide {
                MixBanner(mix: mix, draw: draw, onPlay: onPlay, onMenu: onMenu, onOpen: onOpen)
            } else {
                MixTile(mix: mix, draw: draw, onPlay: onPlay, onMenu: onMenu, onOpen: onOpen)
            }
        }
        .task(id: DrawRequest(round: round, missing: draw == nil)) {
            guard draw == nil else { return }
            // Échec : la tuile reste « Tirage en cours… » et réessaie à sa prochaine apparition
            if let tracks = try? await repository.mix(kind: mix.kind, genre: mix.genre, decade: mix.decade, playlist: mix.playlist),
               !Task.isCancelled {
                onDraw(MixDraw(tracks))
            }
        }
    }
}

private struct MixSectionHeader: View {
    var title: String
    var description: String
    @Environment(\.palette) private var rm

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.rm(.text, size: 22, weight: .extraBold, relativeTo: .title3))
                .tracking(-0.66)
                .foregroundStyle(rm.label)
                .accessibilityAddTraits(.isHeader)
            Text(description)
                .rmStyle(.bodySmall)
                .foregroundStyle(rm.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 3)
    }
}

/// Grille de mix : deux colonnes sur un téléphone, trois ou quatre sur tablette.
private struct MixGrid<Cell: View>: View {
    var mixes: [Mix]
    @ViewBuilder var cell: (Mix) -> Cell
    @Environment(\.contentWidth) private var width

    var body: some View {
        let inner = width - 40
        let columns = inner >= 840 ? 4 : inner >= 560 ? 3 : 2
        GridRows(mixes, columns: columns, spacing: 14, insets: EdgeInsets(top: 11, leading: 20, bottom: 11, trailing: 20), cell: cell)
    }
}

/// « Créer un mix » : un bandeau discret sous vos mix.
private struct CreateMixBanner: View {
    var action: () -> Void
    @Environment(\.palette) private var rm

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(rm.onAccent)
                    .frame(width: 48, height: 48)
                    .background(rm.accent, in: .circle)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Créer un mix")
                        .rmStyle(.titleMedium)
                        .foregroundStyle(rm.label)
                    Text("Choisissez des ingrédients : RustMusic en tire chaque jour une sélection.")
                        .rmStyle(.bodySmall)
                        .foregroundStyle(rm.secondary)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .background(rm.accent.opacity(0.07), in: shape)
            .overlay(shape.strokeBorder(rm.accent.opacity(0.28), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }
}
