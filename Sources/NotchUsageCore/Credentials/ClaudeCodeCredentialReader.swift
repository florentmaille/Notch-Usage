import Foundation

/// Jeton lu dans l'entrée Trousseau de Claude Code. Ne contient jamais le refresh token.
public struct ClaudeCodeToken: Sendable, Equatable {
    public let accessToken: String
    public let subscriptionType: SubscriptionType
    public let expiresAt: Date?
    /// Fin du login de Claude Code : au-delà, il ne renouvelle plus ses jetons et se déconnecte. Seule la date
    /// est lue, jamais le jeton de renouvellement lui-même.
    public let loginEndsAt: Date?

    /// Marge de 60 s : un jeton qui expire dans la minute échouerait au relevé.
    public func isExpired(at now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) < 60
    }
}

public enum ClaudeCodeCredentialReader {
    public static func accessToken(from json: Data) throws(CredentialError) -> ClaudeCodeToken {
        guard let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else {
            throw CredentialError.invalidJSON
        }
        guard let oauth = root["claudeAiOauth"] as? [String: Any] else {
            throw CredentialError.missingOAuthSection
        }
        // À la fin d'une session (limite de durée de l'organisation…), Claude Code garde la section mais vide les jetons.
        guard let token = oauth["accessToken"] as? String, !token.isEmpty else {
            throw CredentialError.signedOut
        }
        return ClaudeCodeToken(
            accessToken: token,
            subscriptionType: SubscriptionType(serviceValue: oauth["subscriptionType"] as? String),
            expiresAt: ResetDateParser.parse(oauth["expiresAt"]),
            loginEndsAt: ResetDateParser.parse(oauth["refreshTokenExpiresAt"])
        )
    }
}
