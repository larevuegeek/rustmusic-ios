import Foundation

// MARK: - Lecteurs du réseau (AirPlay, UPnP/DLNA, Sonos), pilotés par le serveur

/// Un appareil du réseau que le serveur sait faire jouer ; `kind` : « airplay » ou « upnp ».
nonisolated struct NetworkDevice: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var manufacturer: String = ""
    var model: String = ""
    var iconUrl: String?
    var ip: String = ""
    var kind: String = "upnp"

    var isAirplay: Bool { kind == "airplay" }

    enum CodingKeys: String, CodingKey { case id, name, manufacturer, model, iconUrl = "icon_url", ip, kind }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? ""; name = c.v(.name, ""); manufacturer = c.v(.manufacturer, ""); model = c.v(.model, "")
        iconUrl = c.o(.iconUrl); ip = c.v(.ip, ""); kind = c.v(.kind, "upnp")
    }
}

/// Ce que joue l'appareil choisi : sa file (chemins), la position, le volume (0 à 100).
nonisolated struct NetworkPlayerStatus: Decodable, Sendable, Hashable {
    var device: NetworkDevice?
    var volume: Int?
    var radio: String?
    var queue: [String] = []
    var index: Int = 0
    var playing: Bool = false
    var paused: Bool = false
    var position: Double = 0
    var duration: Double = 0

    enum CodingKeys: String, CodingKey { case device, volume, radio, queue, index, playing, paused, position, duration }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        device = c.o(.device); volume = c.int(.volume); radio = c.o(.radio); queue = c.v(.queue, [])
        index = c.int(.index) ?? 0; playing = c.v(.playing, false); paused = c.v(.paused, false)
        position = c.double(.position) ?? 0; duration = c.double(.duration) ?? 0
    }
}

nonisolated struct NetworkStatus: Decodable, Sendable, Hashable {
    var player: NetworkPlayerStatus
    enum CodingKeys: String, CodingKey { case player }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        player = c.v(.player, NetworkPlayerStatus())
    }
}

/// Les familles d'appareils activées sur le serveur (réglage d'administrateur).
nonisolated struct NetworkSettings: Codable, Sendable, Hashable {
    var upnp: Bool = false
    var airplay: Bool = false
    var amp: Bool = false
    enum CodingKeys: String, CodingKey { case upnp, airplay, amp }
    init(upnp: Bool = false, airplay: Bool = false, amp: Bool = false) { self.upnp = upnp; self.airplay = airplay; self.amp = amp }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        upnp = c.v(.upnp, false); airplay = c.v(.airplay, false); amp = c.v(.amp, false)
    }
}

/// `id` absent : retour à la sortie du serveur, aucun appareil.
nonisolated struct NetworkDeviceRequest: Encodable, Sendable {
    var id: String?
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(id, forKey: .id)
    }
    enum CodingKeys: String, CodingKey { case id }
}

nonisolated struct NetworkPlayRequest: Encodable, Sendable {
    var trackIds: [String]
    var start: Int
    enum CodingKeys: String, CodingKey { case trackIds = "track_ids", start }
}

nonisolated struct NetworkEnqueueRequest: Encodable, Sendable {
    var trackIds: [String]
    var next: Bool
    enum CodingKeys: String, CodingKey { case trackIds = "track_ids", next }
}

nonisolated struct NetworkSeekRequest: Encodable, Sendable { var seconds: Double }
nonisolated struct NetworkVolumeRequest: Encodable, Sendable { var volume: Int }
