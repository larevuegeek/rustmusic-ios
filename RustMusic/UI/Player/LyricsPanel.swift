import SwiftUI

/// Le texte des paroles : Sora extra-grasse, serrée, comme les titres de l'app.
private func lyricFont(_ size: CGFloat) -> Font { .rm(.text, size: size, weight: .extraBold, relativeTo: .title) }

/// La ligne chantée s'allume un peu avant son instant, pour ne pas paraître en retard.
private let lyricLeadMs: Int64 = 250

/// Les paroles prêtes à afficher : synchronisées (déjà lues), en texte simple, ou aucune.
nonisolated enum LyricsText: Equatable, Sendable {
    case synced([LyricLine])
    case plain(String)
    case empty

    /// Les paroles synchronisées d'abord, sinon le texte simple ; un texte blanc ne compte pas.
    init(_ lyrics: Lyrics?) {
        if let synced = lyrics?.synced, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self = .synced(parseLrc(synced))
        } else if let plain = lyrics?.plain, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self = .plain(plain)
        } else {
            self = .empty
        }
    }
}

/// L'indice de la ligne chantée à `ms` : la dernière qui a commencé (la première avant le début,
/// comme sur Android). `lines` est trié par instant (`parseLrc`) : recherche dichotomique, la
/// position change quatre fois par seconde.
nonisolated func lyricIndex(at ms: Int64, in lines: [LyricLine]) -> Int {
    var low = 0
    var high = lines.count
    // Invariant : les lignes avant `low` ont commencé, celles à partir de `high` pas encore
    while low < high {
        let mid = (low + high) / 2
        if lines[mid].timeMs <= ms { low = mid + 1 } else { high = mid }
    }
    return max(0, low - 1)
}

/// Les paroles du morceau : synchronisées (la ligne chantée suit la lecture), en texte simple, ou rien.
struct LyricsPanel: View {
    var track: Track
    @Environment(Repository.self) private var repository
    /// La réponse garde le chemin demandé : au changement de morceau, rien de l'ancien ne reste
    /// affiché. Les paroles sont lues (LRC) une fois, à l'arrivée, pas à chaque rendu.
    @State private var loaded: (path: String, text: LyricsText)?

    var body: some View {
        ZStack {
            if let loaded, loaded.path == track.path {
                switch loaded.text {
                case .synced(let lines):
                    SyncedLyrics(lines: lines)
                case .plain(let plain):
                    ScrollView {
                        Text(plain)
                            .font(lyricFont(21))
                            .tracking(-0.4)
                            .lineSpacing(8)
                            .foregroundStyle(onPlayer.opacity(0.88))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 24)
                            .padding(.bottom, 64)
                            .textSelection(.enabled)
                    }
                    .scrollIndicators(.hidden)
                case .empty:
                    PlayerEmptyPanel(
                        image: "ph_microphone_stage_duotone", title: String(localized: "Pas de paroles"),
                        text: String(localized: "Ce morceau n'a pas de paroles enregistrées.")
                    )
                }
            } else {
                ProgressView().tint(onPlayer).controlSize(.regular)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 6)
        .fadeEdges()
        .task(id: track.path) {
            let path = track.path
            let lyrics = await repository.lyrics(path: path)
            guard !Task.isCancelled else { return }
            loaded = (path, LyricsText(lyrics))
        }
    }
}

/// Les paroles synchronisées : la ligne chantée, nette, suit la lecture au quart de la hauteur ;
/// les autres s'estompent et se floutent avec la distance. Un glissement du doigt suspend le suivi
/// 2,5 s ; toucher une ligne y saute.
private struct SyncedLyrics: View {
    var lines: [LyricLine]
    @Environment(Player.self) private var player
    @State private var current = 0
    @State private var userScrolling = false
    @State private var resume: Task<Void, Never>?

    /// La ligne chantée se tient au quart de la hauteur.
    private let anchor = UnitPoint(x: 0, y: 0.25)

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // Les lignes ne changent pas tant que la vue vit (un autre morceau la remplace)
                    ForEach(lines.indices, id: \.self) { i in
                        LyricRow(line: lines[i], active: i == current, distance: abs(i - current), userScrolling: userScrolling) {
                            player.seek(to: Double(lines[i].timeMs) / 1000)
                        }
                        .id(i)
                    }
                }
                .padding(.top, 40)
                .padding(.bottom, 200)
            }
            .scrollIndicators(.hidden)
            // Seul un glissement du doigt suspend le suivi : le défilement automatique ne compte pas
            .onScrollPhaseChange { _, phase in
                switch phase {
                case .tracking, .interacting:
                    resume?.cancel()
                    userScrolling = true
                case .idle where userScrolling:
                    resume?.cancel()
                    resume = Task {
                        try? await Task.sleep(for: .seconds(2.5))
                        guard !Task.isCancelled else { return }
                        userScrolling = false
                    }
                default:
                    break
                }
            }
            .background {
                // Lit la position (quatre fois par seconde) sans redessiner les paroles : seul
                // l'indice de la ligne chantée est remonté quand il change
                LyricClock(lines: lines) { i in if i != current { current = i } }
            }
            .onChange(of: current) {
                guard !userScrolling, !lines.isEmpty else { return }
                withAnimation(.spring(duration: 0.6)) { proxy.scrollTo(current, anchor: anchor) }
            }
            .onAppear { proxy.scrollTo(current, anchor: anchor) }
            .onDisappear { resume?.cancel() }
        }
    }
}

/// La ligne chantée à la position du lecteur. Seule vue des paroles à lire la position.
private struct LyricClock: View {
    var lines: [LyricLine]
    var onLine: (Int) -> Void
    @Environment(Player.self) private var player

    var body: some View {
        let index = lyricIndex(at: Int64(player.clock.position * 1000) + lyricLeadMs, in: lines)
        Color.clear
            .onAppear { onLine(index) }
            .onChange(of: index) { onLine(index) }
    }
}

private struct LyricRow: View {
    var line: LyricLine
    var active: Bool
    var distance: Int
    var userScrolling: Bool
    var action: () -> Void

    var body: some View {
        let alpha: Double = active ? 1 : userScrolling ? 0.6 : distance == 1 ? 0.42 : 0.26
        let blur: CGFloat = active || userScrolling ? 0 : CGFloat(min(distance, 3)) * 1.1
        Button(action: action) {
            Text(line.text.trimmingCharacters(in: .whitespaces).isEmpty ? "♪" : line.text)
                .font(lyricFont(27))
                .tracking(-0.54)
                .lineSpacing(4)
                .foregroundStyle(onPlayer)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
                .padding(.horizontal, 4)
                .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .opacity(alpha)
        .blur(radius: blur)
        .scaleEffect(active ? 1 : 0.97, anchor: .leading)
        .animation(.easeOut(duration: 0.35), value: active)
        .animation(.easeOut(duration: 0.35), value: distance)
        .animation(.easeOut(duration: 0.35), value: userScrolling)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
