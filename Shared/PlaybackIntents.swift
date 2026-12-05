import AppIntents

/// Les boutons du widget. `AudioPlaybackIntent` : le système les exécute dans le processus de
/// l'app (lancée en arrière-plan si elle était fermée), là où vit le lecteur. Le widget ne fait
/// que les déclarer ; leur action est compilée dans l'app seulement.

struct TogglePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Lecture ou pause"
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await WidgetCommands.run(.toggle)
        #endif
        return .result()
    }
}

struct NextTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Morceau suivant"
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await WidgetCommands.run(.next)
        #endif
        return .result()
    }
}

struct PreviousTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Morceau précédent"
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await WidgetCommands.run(.previous)
        #endif
        return .result()
    }
}
