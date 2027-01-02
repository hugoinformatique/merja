import Foundation

/// Ce que l'utilisateur a répondu quand une dictée devait quitter ses machines. La réponse vaut pour un destinataire :
/// si le service change, même depuis le Mac, l'iPhone redemande.
public struct VoiceConsent: Codable, Hashable, Sendable {
  public var place: String
  public var isGiven: Bool

  public init(place: String, isGiven: Bool) { (self.place, self.isGiven) = (place, isGiven) }

  /// La réponse pour ce service, ou `nil` s'il faut demander.
  public static func answer(_ kept: VoiceConsent?, for voice: Voice) -> Bool? {
    guard let place = voice.listener else { return true }
    return kept?.place == place ? kept?.isGiven : nil
  }
}

extension Voice {
  /// Qui entend la voix. `nil` : un service du serveur lui-même, l'enregistrement ne va nulle part ailleurs.
  public var listener: String? {
    switch service {
    case .openai: return "OpenAI"
    case .groq: return "Groq"
    case .wispr: return "Wispr Flow"
    case .own:
      // Une adresse illisible reste montrée telle quelle : ne jamais la croire locale.
      guard let host = URLComponents(string: url)?.host, !host.isEmpty else { return url }
      return ["127.0.0.1", "localhost", "[::1]", "::1"].contains(host.lowercased()) ? nil : host
    case .unknown: return URLComponents(string: url)?.host ?? tr("un autre service")
    }
  }
}
