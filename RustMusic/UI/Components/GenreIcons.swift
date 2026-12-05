import SwiftUI

/// Une icône qui évoque le genre, du plus précis au plus général : la même règle et les mêmes
/// icônes Phosphor « duotone » que RustMusic 0.5 sur le bureau (mapper/home/home_genres.rs).
/// Rend le nom de l'image (Assets.xcassets/Phosphor, en gabarit : se teinte avec `foregroundStyle`).
nonisolated func genreIconName(_ name: String) -> String {
    let n = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
    if has("comedie musicale", "musical", "stage & screen") { return "ph_mask_happy_duotone" }
    if has("film", "soundtrack", "bande originale", "bande-originale", "score", "ost", "games") { return "ph_film_slate_duotone" }
    if has("humour", "humor", "comedy") { return "ph_mask_happy_duotone" }
    if has("spoken word", "poesie") { return "ph_megaphone_duotone" }
    if has("metal", "gothi", "stoner", "doom") { return "ph_skull_duotone" }
    if has("hard rock", "hardrock", "hark rock") { return "ph_lightning_duotone" }
    if has("grunge") { return "ph_drop_duotone" }
    if has("punk", "ska") { return "ph_flame_duotone" }
    if has("psyche") { return "ph_rainbow_duotone" }
    if has("progressi") { return "ph_planet_duotone" }
    if has("new wave", "synthwave", "80s", "annees 80") { return "ph_cassette_tape_duotone" }
    if has("rap", "trap") { return "ph_microphone_stage_duotone" }
    if has("hip hop", "hip-hop", "hiphop") { return "ph_headphones_duotone" }
    if has("jazz", "swing", "bebop", "lounge") { return "ph_martini_duotone" }
    if has("disco", "funk") { return "ph_disco_ball_duotone" }
    if has("r&b", "r & b", "rnb", "rhythm and blues", "soul") { return "ph_heart_duotone" }
    if has("blues") { return "ph_guitar_duotone" }
    if has("downtempo", "chill", "ambient", "trip hop", "trip-hop", "new age", "relax") { return "ph_cloud_moon_duotone" }
    if has("house") { return "ph_speaker_hifi_duotone" }
    if has("dance", "club") { return "ph_disco_ball_duotone" }
    if has("electr", "techno", "trance", "edm", "synth") { return "ph_waveform_duotone" }
    if has("reggae", "dub") { return "ph_leaf_duotone" }
    if has("country", "western", "bluegrass") { return "ph_cactus_duotone" }
    if has("folk", "acoustic", "singer-songwriter", "singer songwriter") { return "ph_campfire_duotone" }
    if has("classi", "opera", "baroque", "orchest", "symphon", "instrumental", "piano") { return "ph_piano_keys_duotone" }
    if has("chanson", "variete", "french", "francais", "franzosisch") { return "ph_microphone_duotone" }
    if has("latin", "salsa", "bossa", "tango") { return "ph_pepper_duotone" }
    if has("monde", "world", "afro") { return "ph_globe_hemisphere_west_duotone" }
    if has("gospel", "religi", "christian", "spiritu") { return "ph_church_duotone" }
    if has("enfant", "child", "kids", "comptine") { return "ph_balloon_duotone" }
    if has("noel", "christmas", "xmas") { return "ph_tree_evergreen_duotone" }
    if has("indie", "inde", "alternati", "alt ", "college") { return "ph_vinyl_record_duotone" }
    if has("top ", "hits") { return "ph_shooting_star_duotone" }
    if has("pop") { return "ph_sparkle_duotone" }
    if has("rock", "garage") { return "ph_guitar_duotone" }
    return "ph_music_notes_duotone"
}

/// L'icône Phosphor duotone d'un genre, à teinter avec `foregroundStyle`. Remplit son cadre.
struct GenreIcon: View {
    var genre: String

    init(_ genre: String) { self.genre = genre }

    var body: some View {
        Image(genreIconName(genre))
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

/// La lueur floue d'une icône (image de l'app en gabarit), de couleur `color` : l'icône teintée,
/// floutée de `radius`. Le cadre donne la taille de l'icône ; la lueur déborde autour.
struct GlowIcon: View {
    var image: String
    var color: Color
    var radius: CGFloat

    init(_ image: String, color: Color, radius: CGFloat) {
        self.image = image
        self.color = color
        self.radius = radius
    }

    var body: some View {
        Image(image)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(color)
            // Le rayon du flou de Compose est plus large que celui de SwiftUI pour le même nombre
            .blur(radius: radius * 0.6)
            .accessibilityHidden(true)
    }
}
