import SwiftUI

/// La fiche du morceau : qualité, fichier audio, tags, écoutes et emplacement, en tuiles de verre.
struct InfoPanel: View {
    var track: Track
    @Environment(Repository.self) private var repository
    /// Tags du fichier (compositeur, commentaire, totaux…) et nom/taille, lus à part du catalogue.
    /// La réponse garde le chemin demandé : au changement de morceau, rien de l'ancien ne reste affiché.
    @State private var loaded: (path: String, details: TrackDetails)?

    var body: some View {
        let details = loaded.flatMap { $0.path == track.path ? $0.details : nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let q = track.quality {
                    HStack(spacing: 10) {
                        QualityBadge(q, onDark: true)
                        Text(q.hiRes ? "Haute résolution, au-delà de la qualité CD" : q.lossless ? "Sans perte, qualité CD" : "Compressé")
                            .font(.rm(.text, size: 13))
                            .foregroundStyle(onPlayer.opacity(0.7))
                    }
                }
                InfoGroup(title: String(localized: "Fichier audio"), rows: technical(details), mono: true)
                InfoGroup(
                    title: String(localized: "Morceau", comment: "Fiche du morceau : groupe des tags (titre, artiste, album…)"),
                    rows: about(details), mono: false
                )
                InfoGroup(
                    title: String(localized: "Écoute", comment: "Fiche du morceau : groupe des écoutes, de la note et du favori"),
                    rows: listening, mono: false
                )
                InfoGroup(
                    title: String(localized: "Emplacement", comment: "Fiche du morceau : groupe du fichier et du dossier"),
                    rows: location(details), mono: true, lines: 4
                )
            }
            .padding(.vertical, 6)
            .padding(.bottom, 10)
        }
        .scrollIndicators(.hidden)
        .task(id: track.path) {
            let path = track.path
            let details = await repository.trackDetails(path: path)
            guard !Task.isCancelled else { return }
            loaded = (path, details)
        }
    }

    private func technical(_ details: TrackDetails?) -> [(String, String?)] {
        let resolution = [
            track.bitsPerSample.flatMap { $0 > 1 ? "\($0) bit" : nil },
            formatKhz(track.sampleRate).map { "\($0) kHz" },
        ].compactMap { $0 }.joined(separator: " · ")
        return [
            (String(localized: "Format", comment: "Fiche du morceau : format audio"), track.formatName),
            (String(localized: "Résolution", comment: "Fiche du morceau : bits et kHz"), resolution.isEmpty ? nil : resolution),
            (String(localized: "Débit", comment: "Fiche du morceau : débit audio"), kbps(track.bitrate).map { "\($0) kb/s" }),
            (String(localized: "Canaux", comment: "Fiche du morceau"), track.channels.map(channelsText)),
            (String(localized: "Durée", comment: "Fiche du morceau"), track.duration.map { formatTime($0) }),
            (
                String(localized: "Taille", comment: "Fiche du morceau : taille du fichier"),
                details?.file?.size.flatMap { $0 > 0 ? formatBytes($0, .megabytes) : nil }
            ),
        ]
    }

    private func about(_ details: TrackDetails?) -> [(String, String?)] {
        let tags = details?.tags
        func ofTotal(_ n: Int?, _ total: Int?) -> String? {
            guard let n else { return nil }
            if let total, total >= n { return "\(n) / \(total)" }
            return "\(n)"
        }
        let disc = track.discNumber > 1 || (tags?.totalDiscs ?? 1) > 1 ? ofTotal(track.discNumber, tags?.totalDiscs) : nil
        return [
            (String(localized: "Titre", comment: "Fiche du morceau"), track.title),
            (String(localized: "Artiste", comment: "Fiche du morceau"), track.artist),
            (String(localized: "Artiste de l'album", comment: "Fiche du morceau"), tags?.albumArtist ?? track.albumArtist),
            (String(localized: "Album", comment: "Fiche du morceau"), track.album),
            (String(localized: "Année", comment: "Fiche du morceau"), yearText(track.year ?? tags?.year)),
            (String(localized: "Genre", comment: "Fiche du morceau : genre musical"), track.genre),
            (String(localized: "Piste", comment: "Fiche du morceau : numéro de piste"), ofTotal(track.trackNumber, tags?.totalTracks)),
            (String(localized: "Disque", comment: "Fiche du morceau : numéro du disque"), disc),
            (String(localized: "Compositeur", comment: "Fiche du morceau"), tags?.composer.nonBlank),
            (String(localized: "Commentaire", comment: "Fiche du morceau : commentaire du fichier"), tags?.comment.nonBlank),
        ]
    }

    private var listening: [(String, String?)] {
        [
            (String(localized: "Écoutes", comment: "Fiche du morceau : nombre d'écoutes"), "\(track.playCount)"),
            (String(localized: "Note", comment: "Fiche du morceau : note sur 5"), track.rating.flatMap { $0 > 0 ? "★ \(decimal($0)) / 5" : nil }),
            (
                String(localized: "Favori", comment: "Fiche du morceau : le morceau est aimé"),
                track.favorite ? String(localized: "Oui", comment: "Fiche du morceau : valeur de « Favori »") : nil
            ),
        ]
    }

    /// « Mono », « Stéréo », « 6 canaux ».
    private func channelsText(_ n: Int) -> String {
        switch n {
        case 1: "Mono"
        case 2: String(localized: "Stéréo")
        default: String(localized: "\(n) canaux", comment: "Nombre de canaux audio")
        }
    }

    private func location(_ details: TrackDetails?) -> [(String, String?)] {
        let path = track.path
        let slash = path.lastIndex(of: "/")
        let folder = slash.map { String(path[..<$0]) }.flatMap { $0.isEmpty ? nil : $0 }
        let name = slash.map { String(path[path.index(after: $0)...]) } ?? path
        return [
            (String(localized: "Fichier", comment: "Fiche du morceau : nom du fichier"), details?.file?.filename ?? name),
            (String(localized: "Dossier", comment: "Fiche du morceau : dossier du fichier"), folder),
        ]
    }
}

/// Un groupe de la fiche : surtitre, puis libellé et valeur par ligne (les valeurs absentes sont omises).
private struct InfoGroup: View {
    var title: String
    var rows: [(String, String?)]
    var mono: Bool
    var lines = 2

    var body: some View {
        let shown = rows.compactMap { label, value in value.map { (label, $0) } }
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Overline(title)
                // Tuile de verre, comme les cartes de l'app
                let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, row in
                        if i > 0 {
                            Rectangle().fill(onPlayer.opacity(0.07)).frame(height: 1).padding(.leading, 16)
                        }
                        // Le libellé garde sa largeur ; la valeur prend le reste et passe à la ligne si besoin
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text(row.0)
                                .font(.rm(.text, size: 14))
                                .foregroundStyle(onPlayer.opacity(0.6))
                                .lineLimit(1)
                                .fixedSize()
                            Text(row.1)
                                .font(mono ? .rm(.mono, size: 13, weight: .regular, relativeTo: .footnote) : .rm(.text, size: 14))
                                .foregroundStyle(onPlayer)
                                .multilineTextAlignment(.trailing)
                                .lineLimit(lines)
                                .truncationMode(.middle)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
                .verticalGlass(shape, fillTop: 0.09, fillBottom: 0.04, edgeTop: 0.18, edgeBottom: 0.03)
            }
        }
    }
}
