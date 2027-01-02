import Foundation
import MerjaKit
import UserNotifications

/// Les notifications de Merja : leur texte, leurs boutons, et de quoi y répondre.
nonisolated enum Notice {
  /// Les catégories sont déclarées une fois pour toutes : une notification peut arriver app fermée.
  typealias Category = AlertKind

  static let allow = "allow"
  static let deny = "deny"
  static let answer = "answer"
  static let resume = "resume"

  static var categories: Set<UNNotificationCategory> {
    func button(_ id: String, _ title: String, _ options: UNNotificationActionOptions, _ symbol: String) -> UNNotificationAction {
      UNNotificationAction(identifier: id, title: title, options: options, icon: UNNotificationActionIcon(systemImageName: symbol))
    }
    func yesNo(_ category: Category, _ matter: Matter) -> UNNotificationCategory {
      UNNotificationCategory(identifier: category.rawValue, actions: [
        button(allow, ChoiceEffect.allowOnce.short(matter), .authenticationRequired, "checkmark"),
        button(deny, ChoiceEffect.deny.short(matter), [.authenticationRequired, .destructive], "xmark"),
      ], intentIdentifiers: [])
    }
    let write = UNTextInputNotificationAction(
      identifier: answer, title: tr("Répondre"), options: .authenticationRequired,
      icon: UNNotificationActionIcon(systemImageName: "arrow.up"), textInputButtonTitle: tr("Envoyer"), textInputPlaceholder: tr("Votre réponse"))
    // La suite se dicte depuis la notification, au poignet comme sur l'iPhone.
    let goOn = UNTextInputNotificationAction(
      identifier: resume, title: tr("Continuer"), options: .authenticationRequired,
      icon: UNNotificationActionIcon(systemImageName: "mic.fill"), textInputButtonTitle: tr("Envoyer"), textInputPlaceholder: tr("Votre message"))
    return [
      UNNotificationCategory(identifier: Category.done.rawValue, actions: [goOn], intentIdentifiers: []),
      yesNo(.approval, .action), yesNo(.plan, .plan), yesNo(.folder, .folder),
      UNNotificationCategory(identifier: Category.question.rawValue, actions: [write], intentIdentifiers: []),
      UNNotificationCategory(identifier: Category.open.rawValue, actions: [], intentIdentifiers: []),
    ]
  }

  /// Remplit une notification reçue. Le contenu ne s'ouvre pas : le texte générique reste, avec la raison.
  static func fill(_ content: UNMutableNotificationContent) {
    let info = content.userInfo
    guard let link = info["link"] as? String, let sealed = info["sealed"] as? String else { return }
    switch Vault.open(link, sealed) {
    case .failure(let why): content.subtitle = why.words
    case .success(let live):
      var about: String?
      if let text = info["about"] as? String, let seal = Vault.seal(link), let data: Data = try? seal.open(text) { about = String(decoding: data, as: UTF8.self) }
      compose(content, note: info["note"] as? String ?? "", about: about, live: live, link: link)
    }
  }

  static func compose(_ content: UNMutableNotificationContent, note: String, about: String?, live: Live, link: String) {
    content.threadIdentifier = link
    guard let text = NoticeText(note: note, about: about, live: live, guarded: Choice.asksFace) else { return }
    write(text, into: content, link: link)
  }

  static func write(_ text: NoticeText, into content: UNMutableNotificationContent, link: String) {
    var info = content.userInfo
    info["link"] = link
    content.threadIdentifier = link
    content.title = text.title
    content.subtitle = text.subtitle
    content.body = text.body
    content.categoryIdentifier = text.kind.rawValue
    if text.urgent { content.interruptionLevel = .timeSensitive }
    if let session = text.session { info["session"] = session }
    if let name = text.name { info["name"] = name }
    if let request = text.request { info["request"] = request }
    if let ask = text.ask, let data = try? JSONEncoder().encode(ask) { info["ask"] = data }
    content.userInfo = info
  }

  /// Le message écrit sous « Continuer ». Vide, il ne part pas.
  static func message(_ action: String, text: String?, info: [AnyHashable: Any]) -> (link: String, session: String, name: String, text: String)? {
    guard action == resume, let link = info["link"] as? String, let session = info["session"] as? String,
      let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty
    else { return nil }
    return (link, session, info["name"] as? String ?? "", text)
  }

  /// La réponse qui correspond au bouton choisi.
  static func reply(to action: String, text: String?, info: [AnyHashable: Any]) -> (link: String, session: String, request: String, reply: ChatReply, label: String)? {
    guard let link = info["link"] as? String, let data = info["ask"] as? Data, let ask = try? JSONDecoder().decode(LiveAsk.self, from: data) else { return nil }
    let reply: (ChatReply, String)?
    switch (action, ask.content) {
    case (allow, let content): reply = content.choices.approval.map { (.choice(.init(id: $0.id)), $0.effect.short(content.matter)) }
    case (deny, let content): reply = content.choices.refusal.map { (.choice(.init(id: $0.id)), $0.effect.short(content.matter)) }
    case (answer, .question(let question)):
      reply = text.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : (.answers(.init(answers: [question.id: [$0]])), $0) }
    default: reply = nil
    }
    return reply.map { (link, ask.session, ask.request, $0.0, $0.1) }
  }
}
