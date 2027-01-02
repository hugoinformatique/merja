import AppIntents
import Foundation

/// Ouvre l'app sur l'écran d'une nouvelle session.
nonisolated struct StartSessionIntent: AppIntent {
  static let title: LocalizedStringResource = "Nouvelle session" // fr : lu par iOS, traduit dans Localizable.xcstrings
  static let description = IntentDescription("Ouvre Merja, prêt à confier une tâche à un agent.") // fr : lu par iOS, traduit dans Localizable.xcstrings
  static let openAppWhenRun = true

  func perform() async throws -> some IntentResult {
    let server = Vault.shared.string(forKey: Choice.current) ?? ""
    Vault.shared.set(Place.newSession(server).url.absoluteString, forKey: Place.pendingKey)
    NotificationCenter.default.post(name: Place.pendingName, object: nil)
    return .result()
  }
}
