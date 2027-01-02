#if !os(watchOS)
import Foundation

/// La reprise et le changement de sujet dans la démonstration : une conversation longue, et une carte
/// pour qui écrit le mot « sujet ».
extension DemoServer {
  static let long = "demo-4"

  private static var written: String {
    tr(
      """
      But : des totaux de facture justes, au centime près
      Fait : la TVA est calculée ligne par ligne
      Reste à faire : relire l’arrondi du total
      Contrôles : npm test
      """)
  }

  /// `nil` : la demande est pour le reste de la démonstration.
  func carryAnswer(_ request: WireRequest, _ path: [String]) throws -> Data? {
    guard path.count == 3, path[0] == "sessions", path[2] == "recap" || path[2] == "topic" else { return nil }
    let id = path[1]
    guard let index = sessions.firstIndex(where: { $0.id == id }) else { throw Failure("session_not_found") }
    func body<T: Decodable>(_ type: T.Type) throws -> T { try MerjaAPI.decode(type, from: request.body ?? Data()) }
    switch (request.method, path[2]) {
    case ("GET", "recap"):
      // Sans durée, l'écriture finit à la deuxième lecture.
      let found = recaps[id] ?? Recap(state: RecapState.none)
      if pace == .zero, found.state == .writing { write(id, .agent) }
      return try answer(found)
    case ("POST", "recap"):
      guard sessions[index].kind.talks else { throw Failure("recap_unavailable") }
      if recaps[id]?.state == .writing { return try answer(recaps[id]) }
      sessions[index].recap = true
      if try body(AskRecap.self).source == .merja { write(id, .merja) } else {
        recaps[id] = Recap(source: .agent, state: .writing)
        announce(.sessions, id)
        if pace > .zero {
          _ = Task {
            try await Task.sleep(for: pace * 3)
            if recaps[id]?.state == .writing { write(id, .agent) }
          }
        }
      }
      return try answer(recaps[id])
    case ("DELETE", "recap"):
      forgetRecap(id)
      return Data()
    case ("GET", "topic"): return try answer(TopicState(topic: topics[id]))
    case ("POST", "topic"):
      let action = try body(DecideTopic.self).action
      guard let topic = topics[id] else { throw Failure("topic_not_found") }
      var opened: Session?
      if action == .open {
        let origin = sessions[index]
        opened = try open(CreateSession(
          accountId: origin.accountId, continues: id, cwd: origin.cwd, kind: origin.kind, model: origin.model, name: topic.title, prompt: topic.request))
      }
      settleTopic(id)
      if action == .stay { said(id, SendMessage(files: [], images: [], text: tr("Continuez ici."))) }
      return try answer(TopicOutcome(session: opened))
    default: return nil
    }
  }

  private func write(_ id: String, _ source: RecapSource) {
    recaps[id] = Recap(createdAtMs: now, source: source, state: .ready, text: Self.written)
    announce(.chat, id)
    announce(.sessions, id)
  }

  func forgetRecap(_ id: String) {
    recaps[id] = nil
    if let index = sessions.firstIndex(where: { $0.id == id }) { sessions[index].recap = false }
    announce(.sessions, id)
  }

  /// La session neuve garde son origine, dont la reprise a servi.
  func continued(_ session: inout Session, from origin: String) {
    (session.continues, session.recap, session.topic) = (origin, false, false)
    if let index = sessions.firstIndex(where: { $0.id == session.id }) { sessions[index] = session }
    forgetRecap(origin)
  }

  func propose(_ id: String, _ text: String) {
    change(id) { $0.items.append(self.item(($0.items.last?.order ?? 0) + 1, .user(.init(images: 0, text: text)))) }
    topics[id] = SessionTopic(createdAtMs: now, request: text, title: tr("Lettre aux clients"))
    if let index = sessions.firstIndex(where: { $0.id == id }) { sessions[index].topic = true }
    announce(.sessions, id)
  }

  func settleTopic(_ id: String) {
    guard topics[id] != nil else { return }
    topics[id] = nil
    if let index = sessions.firstIndex(where: { $0.id == id }) { sessions[index].topic = false }
    announce(.sessions, id)
  }
}
#endif
