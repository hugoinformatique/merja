import AppIntents
import MerjaKit

nonisolated extension NotifyMode {
  static let key = "notifyMode"
  /// Nom du bouton du centre de contrôle.
  static let control = "notify"

  static var current: NotifyMode { Vault.shared.string(forKey: key).flatMap(NotifyMode.init(rawValue:)) ?? .always }

  func save() { Vault.shared.set(rawValue, forKey: Self.key) }
}

/// Le bouton du centre de contrôle. `LiveActivityIntent` : il s'exécute dans l'app, qui seule sait
/// s'inscrire auprès des serveurs.
nonisolated struct NotifyModeIntent: LiveActivityIntent {
  static let title: LocalizedStringResource = "Changer le mode de notification" // fr : lu par iOS, traduit dans Localizable.xcstrings
  static let isDiscoverable = false

  /// Posé par l'app à son lancement : ce fichier est aussi compilé dans les extensions, qui ne la voient pas.
  @MainActor static var apply: (@MainActor @Sendable (NotifyMode) async -> Void)?

  init() {}

  func perform() async throws -> some IntentResult {
    let next = NotifyMode.current.next
    if let apply = await Self.apply { await apply(next) } else { next.save() }
    return .result()
  }
}
