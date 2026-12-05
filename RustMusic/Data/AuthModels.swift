import Foundation

// MARK: - Serveur et session

nonisolated struct ServerInfo: Codable, Sendable, Hashable {
    var product: String?
    var name: String?
    var id: String?
    var api: Int?
    var installed: Bool = true
    var version: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        product = c.o(.product); name = c.o(.name); id = c.o(.id); api = c.int(.api)
        installed = c.v(.installed, true); version = c.o(.version)
    }
}

nonisolated struct LoginRequest: Encodable, Sendable { var login: String; var password: String }
nonisolated struct TwoFactorRequest: Encodable, Sendable { var challenge: String; var code: String }
nonisolated struct RefreshRequest: Encodable, Sendable {
    var refreshToken: String
    enum CodingKeys: String, CodingKey { case refreshToken = "refresh_token" }
}
nonisolated struct PairingClaimRequest: Encodable, Sendable { var code: String }

nonisolated struct AppSession: Codable, Sendable {
    var sessionId: String?
    var accessToken: String
    var expiresIn: Int64 = 900
    var refreshToken: String
    var refreshExpiresIn: Int64?

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id", accessToken = "access_token", expiresIn = "expires_in"
        case refreshToken = "refresh_token", refreshExpiresIn = "refresh_expires_in"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = c.o(.sessionId)
        accessToken = try c.decode(String.self, forKey: .accessToken)
        expiresIn = c.int64(.expiresIn) ?? 900
        refreshToken = try c.decode(String.self, forKey: .refreshToken)
        refreshExpiresIn = c.int64(.refreshExpiresIn)
    }
}

nonisolated struct LoginData: Decodable, Sendable {
    var twoFactor: Bool
    var challenge: String?
    var session: AppSession?

    enum CodingKeys: String, CodingKey { case twoFactor = "two_factor", challenge, session }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        twoFactor = c.v(.twoFactor, false); challenge = c.o(.challenge); session = c.o(.session)
    }
}

nonisolated struct UserData: Codable, Sendable, Hashable {
    var id: String
    var username: String
    var email: String?
    var displayName: String?
    var role: String?

    enum CodingKeys: String, CodingKey { case id, username, email, displayName = "display_name", role }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id) ?? ""; username = c.v(.username, ""); email = c.o(.email)
        displayName = c.o(.displayName); role = c.o(.role)
    }
}

nonisolated struct Profil: Codable, Sendable, Hashable, Identifiable {
    var id: Int64
    var name: String
    var avatar: String?
    var icon: String?
    var color: String = "#10b981"
    var role: String = ""
    var isActive: Bool = false

    enum CodingKeys: String, CodingKey { case id, name, avatar, icon, color, role, isActive = "is_active" }

    init(id: Int64, name: String, avatar: String? = nil, icon: String? = nil, color: String = "#10b981", role: String = "", isActive: Bool = false) {
        self.id = id; self.name = name; self.avatar = avatar; self.icon = icon; self.color = color; self.role = role; self.isActive = isActive
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.int64(.id) ?? 0; name = c.v(.name, ""); avatar = c.o(.avatar); icon = c.o(.icon)
        color = c.v(.color, "#10b981"); role = c.v(.role, ""); isActive = c.v(.isActive, false)
    }
}

nonisolated struct MeResponse: Codable, Sendable {
    var user: UserData
    var profils: [Profil]

    enum CodingKeys: String, CodingKey { case user, profils }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        user = try c.decode(UserData.self, forKey: .user)
        profils = c.v(.profils, [])
    }
}
