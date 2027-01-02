import ActivityKit
import Foundation
import MerjaKit
import Synchronization

/// L'activité en direct d'un serveur : une seule pour tous ses agents. L'agent la nomme dans ses envois
/// (`attributes-type`), son nom et ses champs font donc partie du contrat.
nonisolated struct AgentsAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    /// Appareil dont la clé ouvre ce contenu.
    var link: String
    /// Secondes depuis 1970.
    var at: Int
    /// `Live` chiffré : Apple le transporte sans pouvoir le lire.
    var sealed: String
    /// Ce que devient une réponse donnée depuis l'île. Jamais envoyé par l'agent.
    var reply: Reply?
  }

  enum Reply: Codable, Hashable {
    case sending(String)
    case failed(String)
  }

  var link: String
}

nonisolated extension AgentsAttributes.ContentState {
  init?(_ live: Live, link: String, reply: AgentsAttributes.Reply? = nil) {
    guard let sealed = try? Vault.seal(link)?.close(live) else { return nil }
    self.init(link: link, at: live.atMs / 1000, sealed: sealed, reply: reply)
  }

  var read: Result<Live, Unreadable> { Vault.open(link, sealed) }
  var live: Live? { try? read.get() }
  /// Pourquoi l'état ne s'ouvre pas.
  var trouble: String? { if case .failure(let why) = read { why.words } else { nil } }
}

/// L'activité affichée par le système, vue de l'app. ActivityKit interroge iOS et attend sa réponse, même pour
/// s'abonner : jusqu'à trente-neuf secondes mesurées sur une machine chargée. Tout passe donc par ici, hors du
/// fil qui dessine l'écran.
nonisolated enum Island {
  /// Au-delà, l'état affiché se présente comme ancien.
  static let staleAfter: TimeInterval = 12 * 60

  static func content(_ live: Live, _ link: String, reply: AgentsAttributes.Reply? = nil) -> ActivityContent<AgentsAttributes.ContentState>? {
    AgentsAttributes.ContentState(live, link: link, reply: reply).map {
      ActivityContent(state: $0, staleDate: .now.addingTimeInterval(staleAfter), relevanceScore: live.waiting > 0 ? 100 : 50)
    }
  }

  /// En essai, un appel depuis le fil principal arrête l'app : tous les parcours échouent.
  private static func leaveMain() { assert(!Thread.isMainThread, "ActivityKit fait attendre l'écran") } // fr : message d'assertion

  private static func system() -> [Activity<AgentsAttributes>] {
    leaveMain()
    return Activity<AgentsAttributes>.activities
  }

  /// Celles que l'app termine elle-même : leur disparition n'est pas un geste de l'utilisateur.
  private static let ours = Mutex<Set<String>>([])

  @concurrent private static func close(_ activity: Activity<AgentsAttributes>, _ content: ActivityContent<AgentsAttributes.ContentState>?, _ policy: ActivityUIDismissalPolicy) async {
    let id = activity.id
    _ = ours.withLock { $0.insert(id).inserted }
    await activity.end(content, dismissalPolicy: policy)
  }

  private static func onScreen() -> [Activity<AgentsAttributes>] {
    system().filter { $0.activityState == .active || $0.activityState == .stale }
  }

  private static func activities(_ link: String) -> [Activity<AgentsAttributes>] {
    onScreen().filter { $0.attributes.link == link }
  }

  private static func allowed() -> Bool {
    leaveMain()
    return ActivityAuthorizationInfo().areActivitiesEnabled
  }

  private static func request(_ content: ActivityContent<AgentsAttributes.ContentState>, _ link: String, pushes: Bool) {
    leaveMain()
    _ = try? Activity.request(attributes: AgentsAttributes(link: link), content: content, pushType: pushes ? .token : nil)
  }

  @concurrent static func isAllowed() async -> Bool { allowed() }
  @concurrent static func isShown(_ link: String) async -> Bool { !activities(link).isEmpty }

  /// De quoi désigner une activité. L'objet d'ActivityKit, lui, ne passe pas d'un fil à l'autre.
  struct Shown: Sendable {
    var id: String
    var link: String
    init(_ activity: Activity<AgentsAttributes>) { (id, link) = (activity.id, activity.attributes.link) }
  }

  @concurrent static func all() async -> [Shown] { system().map(Shown.init) }

  @concurrent static func startTokens(_ heard: @MainActor @Sendable (Data) async -> Void) async {
    leaveMain()
    for await token in Activity<AgentsAttributes>.pushToStartTokenUpdates { await heard(token) }
  }

  @concurrent static func newcomers(_ found: @MainActor @Sendable (Shown) -> Void) async {
    leaveMain()
    for await activity in Activity<AgentsAttributes>.activityUpdates { await found(Shown(activity)) }
  }

  @concurrent static func tokens(of shown: Shown, _ heard: @MainActor @Sendable (Data) async -> Void) async {
    guard let activity = system().first(where: { $0.id == shown.id }) else { return }
    for await token in activity.pushTokenUpdates { await heard(token) }
  }

  enum Fate: Sendable {
    /// Terminée par l'app, le serveur ou iOS.
    case over
    /// Retirée d'un geste.
    case swiped
    /// iOS a cessé d'en parler.
    case unheard
  }

  /// Ce qu'il advient de l'activité, même terminée avant qu'on la suive.
  @concurrent static func fate(of shown: Shown) async -> Fate {
    guard let activity = system().first(where: { $0.id == shown.id }), activity.activityState == .active || activity.activityState == .stale else { return .over }
    for await state in activity.activityStateUpdates {
      if state == .ended { return .over }
      // Directement retirée, sans avoir été terminée.
      if state == .dismissed { return ours.withLock { $0.contains(shown.id) } ? .over : .swiped }
    }
    return .unheard
  }

  /// Une seule activité par serveur relié : les autres se terminent tout de suite.
  @concurrent static func tidy(_ servers: Set<String>) async {
    let shown = onScreen()
    let surplus = ShownActivity.surplus(shown.map { ShownActivity(id: $0.id, link: $0.attributes.link, at: $0.content.state.at) }, servers: servers)
    for activity in shown where surplus.contains(activity.id) { await close(activity, nil, .immediate) }
  }

  /// Serveurs dont l'activité affichée ne s'ouvre pas.
  @concurrent static func unreadable() async -> [String] {
    onScreen().filter { $0.content.state.live == nil }.map(\.attributes.link)
  }

  @concurrent static func begin(_ live: Live, _ link: String, pushes: Bool) async {
    if let content = content(live, link) { request(content, link, pushes: pushes) }
  }

  @concurrent static func update(_ live: Live, _ link: String, reply: AgentsAttributes.Reply? = nil) async {
    guard let content = content(live, link, reply: reply) else { return }
    for activity in activities(link) { await activity.update(content) }
  }

  /// Annote l'état affiché, sans attendre le serveur.
  @concurrent static func note(_ reply: AgentsAttributes.Reply?, _ link: String) async {
    for activity in activities(link) {
      var state = activity.content.state
      state.reply = reply
      await activity.update(ActivityContent(state: state, staleDate: activity.content.staleDate, relevanceScore: 100))
    }
  }

  @concurrent static func end(_ link: String, live: Live? = nil, after: TimeInterval = 0) async {
    for activity in activities(link) {
      await close(activity, live.flatMap { content($0, link) }, after == 0 ? .immediate : .after(.now.addingTimeInterval(after)))
    }
  }

  @concurrent static func endAll() async {
    for activity in system() { await close(activity, nil, .immediate) }
  }
}
