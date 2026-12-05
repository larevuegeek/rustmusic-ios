import SwiftUI

/// Tailles proposées pour le cache d'écoute, en Mo.
private let cacheSizes = [512, 1024, 2048, 5120, 10240]

private func sizeLabel(_ mb: Int) -> String {
    mb >= 1024
        ? String(localized: "\(mb / 1024) Go", comment: "Taille du cache d'écoute, en gigaoctets")
        : String(localized: "\(mb) Mo", comment: "Taille du cache d'écoute, en mégaoctets")
}

private struct Usage: Sendable {
    var audio: Int64
    var tracks: Int
    var covers: Int64
}

/// Stockage : le cache d'écoute (taille au choix, place prise, morceaux gardés en entier) et
/// celui des pochettes, chacun avec « Vider ».
struct StorageSection: View {
    var title: String?
    @Environment(SessionStore.self) private var store
    @Environment(Player.self) private var player
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var rm
    @State private var usage: Usage?
    @State private var version = 0
    @State private var confirmClear = false

    var body: some View {
        let mb = store.session.audioCacheMb
        let maxBytes = Int64(mb) * 1024 * 1024
        let used = usage?.audio ?? 0
        SettingsSection(title) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Cache d'écoute").rmStyle(.bodyLarge)
                    Spacer()
                    ChoiceMenu(
                        String(localized: "Cache d'écoute"), options: cacheSizes.map(sizeLabel), selected: cacheSizes.firstIndex(of: mb) ?? 0,
                        onSelect: { i in resize(cacheSizes[i]) }
                    ) {
                        HStack(spacing: 4) {
                            Text(sizeLabel(mb)).rmStyle(.bodyMedium)
                            SettingsMenuChevron()
                        }
                        .foregroundStyle(rm.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                }
                Text("Les morceaux écoutés restent sur le téléphone : réécoute sans téléchargement, et lecture sans réseau.")
                    .rmStyle(.bodySmall)
                    .foregroundStyle(rm.secondary)
                    .padding(.top, 2)
                // Jauge : place prise sur la limite choisie
                ProgressView(value: min(1, max(0, Double(used) / Double(max(maxBytes, 1)))))
                    .progressViewStyle(.linear)
                    .tint(rm.accent)
                    .padding(.top, 14)
                HStack {
                    Text(usage.map { formatBytes($0.audio, .cache) + " · " + String(localized: "\($0.tracks) morceaux gardés", comment: "Morceaux gardés en entier dans le cache d'écoute") } ?? "…")
                        .rmStyle(.bodySmall)
                        .foregroundStyle(rm.secondary)
                    Spacer()
                    if used > 0 { TextAction(String(localized: "Vider", comment: "Vider un cache")) { confirmClear = true } }
                }
                .frame(minHeight: 32)
                .padding(.top, 6)
            }
            .padding(.vertical, 8)
            .alert("Vider le cache d'écoute ?", isPresented: $confirmClear) {
                Button("Annuler", role: .cancel) {}
                Button("Vider", role: .destructive) { clearAudio() }
            } message: {
                Text("Les morceaux seront de nouveau téléchargés à la prochaine écoute, et ne seront plus lisibles hors ligne.")
            }

            SettingRow(String(localized: "Pochettes", comment: "Cache des pochettes d'albums"), subtitle: usage.map { formatBytes($0.covers, .cache) } ?? "…", icon: nil, subtitleLines: nil) {
                if (usage?.covers ?? 0) > 0 { TextAction(String(localized: "Vider", comment: "Vider un cache")) { clearCovers() } }
            }
            .task(id: version) { await measure() }
        }
    }

    private func measure() async {
        let cache = player.audioCache
        usage = await Task.detached(priority: .utility) {
            Usage(audio: cache.usedBytes, tracks: cache.completeCount, covers: ImagePipeline.shared.diskSize())
        }.value
    }

    private func resize(_ mb: Int) {
        // Le lecteur suit aussi `audioCacheMb` ; on applique ici pour mesurer juste après
        store.update { $0.audioCacheMb = mb }
        let cache = player.audioCache
        Task {
            await Task.detached(priority: .utility) { cache.resize(bytes: Int64(mb) * 1024 * 1024) }.value
            version += 1
        }
    }

    private func clearAudio() {
        let cache = player.audioCache
        Task {
            await Task.detached(priority: .utility) { cache.clear() }.value
            version += 1
            nav.show(String(localized: "Cache d'écoute vidé"))
        }
    }

    /// Effacer le disque prend du temps : jamais sur le fil principal.
    private func clearCovers() {
        Task {
            await Task.detached(priority: .utility) { ImagePipeline.shared.clear() }.value
            version += 1
            nav.show(String(localized: "Pochettes effacées"))
        }
    }
}
