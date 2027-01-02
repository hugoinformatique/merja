import AppIntents
import MerjaKit

/// Une session, telle que Siri et Raccourcis la connaissent.
struct SessionEntity: AppEntity {
  static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Session") // fr : lu par iOS, traduit dans Localizable.xcstrings
  static let defaultQuery = SessionQuery()

  var id: String
  var name: String
  var folder: String
  var mood: String

  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(Format.joined([folder, mood]))") }

  init(_ line: LiveLine) { (id, name, folder, mood) = (line.session, line.name, line.folder ?? "", line.mood.words) }
}

struct SessionQuery: EntityStringQuery {
  func entities(for ids: [String]) async throws -> [SessionEntity] { (Snapshot.live?.lines ?? []).filter { ids.contains($0.session) }.map(SessionEntity.init) }
  func entities(matching text: String) async throws -> [SessionEntity] { (Snapshot.live?.lines ?? []).filter { $0.name.localizedStandardContains(text) }.map(SessionEntity.init) }
  func suggestedEntities() async throws -> [SessionEntity] { (Snapshot.live?.lines ?? []).map(SessionEntity.init) }
}

/// « Que font mes agents ? » : une phrase, sans ouvrir l'app.
struct AgentsStatusIntent: AppIntent {
  static let title: LocalizedStringResource = "État des agents" // fr : lu par iOS, traduit dans Localizable.xcstrings
  static let description = IntentDescription("Dit ce que font vos agents en ce moment.") // fr : lu par iOS, traduit dans Localizable.xcstrings
  static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

  func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
    guard let id = Vault.shared.string(forKey: Choice.current), let api = Access.api(id) else { return .result(value: "", dialog: "\(tr("Aucun serveur n’est relié à Merja."))") }
    guard let live = try? await api.live() else { return .result(value: "", dialog: "\(tr("Le serveur ne répond pas. Vérifiez Tailscale."))") }
    Snapshot.live = live
    var words = "\(live.headline)."
    if let ask = live.ask { words += " \(ask.content.title)." }
    return .result(value: words, dialog: "\(words)")
  }
}

struct OpenSessionIntent: OpenIntent {
  static let title: LocalizedStringResource = "Ouvrir une session" // fr : lu par iOS, traduit dans Localizable.xcstrings

  @Parameter(title: "Session") var target: SessionEntity // fr : lu par iOS, traduit dans Localizable.xcstrings

  func perform() async throws -> some IntentResult {
    if let server = Vault.shared.string(forKey: Choice.current) { await MainActor.run { AppModel.shared.go(to: .session(server: server, id: target.id)) } }
    return .result()
  }
}

/// Siri répond sans ouvrir l'app, iPhone verrouillé compris : le Trousseau s'ouvre depuis le premier
/// déverrouillage. Aucune de ces phrases n'autorise quoi que ce soit.
private struct SiriLine {
  var session: Session
  var api: MerjaAPI

  /// Sinon, la phrase qui dit pourquoi.
  struct Refusal: Error { var words: String }

  static func open(_ chosen: SessionEntity?, waitingFirst: Bool = false) async throws(Refusal) -> SiriLine {
    // Qui a demandé Face ID à l'ouverture n'attend pas que Siri lise ses agents à sa place.
    if Choice.isOn(LockChoice.key, default: false) { throw Refusal(words: tr("Merja est verrouillé par Face ID. Ouvrez l’app.")) }
    guard let id = Vault.shared.string(forKey: Choice.current) else { throw Refusal(words: tr("Aucun serveur n’est relié à Merja.")) }
    guard let api = Access.api(id) else { throw Refusal(words: tr("Je n’ai pas accès à votre serveur. Déverrouillez l’iPhone, puis réessayez.")) }
    let sessions: [Session]
    do { sessions = try await api.sessions() } catch { throw Refusal(words: spoken(error)) }
    guard let chosen else {
      guard let latest = Spoken.latest(sessions, waitingFirst: waitingFirst) else { throw Refusal(words: tr("Aucune conversation n’est ouverte avec un agent.")) }
      return SiriLine(session: latest, api: api)
    }
    guard let session = sessions.first(where: { $0.id == chosen.id }) else { throw Refusal(words: tr("\(chosen.name) n’existe plus.")) }
    guard session.kind.talks, session.state == .running else { throw Refusal(words: tr("\(session.name) n’est pas une conversation ouverte.")) }
    return SiriLine(session: session, api: api)
  }

  nonisolated static func spoken(_ error: any Error) -> String {
    let failure = error as? Failure ?? .offline
    return "\(failure.what). \(failure.fix)"
  }
}

struct AskAgentIntent: AppIntent {
  static let title: LocalizedStringResource = "Demander à un agent" // fr : lu par iOS, traduit dans Localizable.xcstrings
  static let description = IntentDescription("Envoie une demande à un agent, sans ouvrir Merja.") // fr : lu par iOS, traduit dans Localizable.xcstrings
  static let authenticationPolicy = IntentAuthenticationPolicy.alwaysAllowed

  @Parameter(title: "Session") var session: SessionEntity? // fr : lu par iOS, traduit dans Localizable.xcstrings
  @Parameter(title: "Demande", requestValueDialog: "Que voulez-vous lui demander ?") var message: String // fr : lu par iOS, traduit dans Localizable.xcstrings

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return .result(dialog: "\(tr("Rien n’a été envoyé."))") }
    do {
      let line = try await SiriLine.open(session)
      try await line.api.say(line.session.id, text)
      return .result(dialog: "\(line.session.working == true ? tr("Envoyé à \(line.session.name), qui le lira à la prochaine étape.") : tr("Envoyé à \(line.session.name)."))")
    } catch let refusal as SiriLine.Refusal {
      return .result(dialog: "\(refusal.words)")
    } catch {
      return .result(dialog: "\(tr("Rien n’a été envoyé. \(SiriLine.spoken(error))"))")
    }
  }
}

struct LastReplyIntent: AppIntent {
  static let title: LocalizedStringResource = "Dernière réponse" // fr : lu par iOS, traduit dans Localizable.xcstrings
  static let description = IntentDescription("Dit la dernière réponse d’un agent, ou qu’il vous attend.") // fr : lu par iOS, traduit dans Localizable.xcstrings
  static let authenticationPolicy = IntentAuthenticationPolicy.alwaysAllowed

  @Parameter(title: "Session") var session: SessionEntity? // fr : lu par iOS, traduit dans Localizable.xcstrings

  func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
    var words: String
    do {
      let line = try await SiriLine.open(session, waitingFirst: true)
      let chat = try await line.api.chat(line.session.id)
      words = Spoken.news(chat, name: line.session.name, tool: line.session.toolName)
    } catch let refusal as SiriLine.Refusal {
      words = refusal.words
    } catch {
      words = SiriLine.spoken(error)
    }
    return .result(value: words, dialog: "\(words)")
  }
}

struct MerjaShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: AskAgentIntent(),
      phrases: ["Demander à un agent avec \(.applicationName)", "Demander à \(.applicationName)", "Envoyer une demande avec \(.applicationName)", "Demander à \(\.$session) dans \(.applicationName)"], // fr : lu par iOS, traduit dans AppShortcuts.xcstrings
      shortTitle: "Demander à un agent", systemImageName: "waveform") // fr : lu par iOS, traduit dans Localizable.xcstrings
    AppShortcut(
      intent: LastReplyIntent(),
      phrases: ["Dernière réponse de \(.applicationName)", "Que répond \(.applicationName)", "Dernière réponse de \(\.$session) dans \(.applicationName)"], // fr : lu par iOS, traduit dans AppShortcuts.xcstrings
      shortTitle: "Dernière réponse", systemImageName: "text.bubble") // fr : lu par iOS, traduit dans Localizable.xcstrings
    AppShortcut(intent: AgentsStatusIntent(), phrases: ["Que font mes agents dans \(.applicationName)", "État de \(.applicationName)"], shortTitle: "État des agents", systemImageName: "list.bullet") // fr : lu par iOS, traduit dans Localizable.xcstrings
    AppShortcut(intent: StartSessionIntent(), phrases: ["Nouvelle session \(.applicationName)", "Lancer un agent avec \(.applicationName)"], shortTitle: "Nouvelle session", systemImageName: "plus") // fr : lu par iOS, traduit dans Localizable.xcstrings
    AppShortcut(intent: OpenSessionIntent(), phrases: ["Ouvrir \(\.$target) dans \(.applicationName)"], shortTitle: "Ouvrir une session", systemImageName: "bubble.left") // fr : lu par iOS, traduit dans Localizable.xcstrings
  }
}
