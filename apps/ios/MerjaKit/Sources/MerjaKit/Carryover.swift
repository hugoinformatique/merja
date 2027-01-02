/// Continuer dans une session neuve, et le changement de sujet : les phrases, les seuils et les choix.
/// Les mêmes mots que sur le Mac.
public enum Carryover {
  public static var offer: String { tr("Continuer dans une nouvelle session") }
  public static var offerBody: String { tr("L’agent résume le travail, vous relisez, puis une session neuve reprend.") }
  public static var writing: String { tr("L’agent écrit la reprise…") }
  public static var waiting: String { tr("L’agent écrira la reprise dès qu’il aura fini.") }
  public static var ready: String { tr("Reprise prête à relire") }
  public static var failed: String { tr("La reprise n’a pas pu être écrite") }
  public static var review: String { tr("Relisez la reprise") }
  public static var prepared: String { tr("Reprise préparée par Merja à partir de la conversation, sans l’agent. Complétez-la si besoin.") }
  public static var kept: String { tr("L’ancienne conversation reste telle quelle.") }
  public static var open: String { tr("Ouvrir la session") }
  /// La demande de reprise, dans la liste « À la suite » : la retirer annule la reprise.
  public static var queued: String { tr("Écrire la reprise") }

  /// Ni un terminal ni un outil sans chat, et rien avec un agent qui ne sait pas le faire.
  public static func offered(_ session: Session, capable: Bool) -> Bool { capable && session.kind.talks }

  public enum Stage: Hashable, Sendable {
    /// Rien n'est demandé.
    case idle
    case writing(String)
    case review
    case failed
  }

  /// `queued` : la demande de reprise attend encore la fin du travail en cours.
  public static func stage(_ recap: Recap?, queued: Int) -> Stage {
    guard let recap else { return .idle }
    return switch recap.state {
    case .writing: .writing(queued > 0 ? waiting : writing)
    case .ready: .review
    case .failed: .failed
    case RecapState.none, .unknown: .idle
    }
  }

  /// La ligne qui le rappelle dans la conversation.
  public static func line(_ recap: Recap?, queued: Int) -> String? {
    switch stage(recap, queued: queued) {
    case .idle: nil
    case .writing(let text): text
    case .review: ready
    case .failed: failed
    }
  }

  public static func folder(_ path: String) -> String { tr("Elle s’ouvrira dans le même dossier\u{a0}: \(path)") }

  /// Une conversation part chez un autre outil ou un autre compte : il faut le dire avant.
  public static func sending(tool: String, sameTool: Bool, account: String?, sameAccount: Bool) -> String? {
    if !sameTool { return tr("Ce texte sera envoyé à \(tool).") }
    if let account, !sameAccount { return tr("Ce texte sera envoyé à \(account).") }
    return nil
  }

  /// Un outil vers qui continuer : ceux qui ont un chat.
  public struct Target: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var kind: SessionKind { id == "claude" ? .claude : id == "codex" ? .codex : .assistant }
    public var assistant: String? { kind == .assistant ? id : nil }
    public var account: ToolId? { ToolId(rawValue: id) }
  }

  public static func target(of session: Session) -> String { session.assistant ?? session.kind.rawValue }

  /// Ceux qui sont installés, et toujours celui de la session.
  public static func targets(of session: Session, tools: [Tool]?, assistants: [Assistant]?, chatAssistants: Bool) -> [Target] {
    var found = tools.map { $0.filter(\.installed).map { Target(id: $0.id.rawValue, name: $0.name) } }
      ?? [Target(id: "claude", name: "Claude Code"), Target(id: "codex", name: "Codex")]
    if chatAssistants {
      found += (assistants ?? []).filter { $0.installed && ($0.id == "vibe" || $0.id == "gemini") }.map { Target(id: $0.id, name: $0.name) }
    }
    let own = target(of: session)
    if !found.contains(where: { $0.id == own }) { found.insert(Target(id: own, name: session.toolName), at: 0) }
    return found
  }

  /// À la limite du compte : où continuer. Proposé, jamais choisi d'office. Le même outil d'abord.
  public static func elsewhere(_ ranked: [(tool: String, advice: Advisor.Advice)], tool: String, account: String?) -> (tool: String, account: String)? {
    let free = ranked.filter { item in
      if case .blocked = item.advice.reason { return false }
      return item.advice.accountId != account
    }
    return (free.first { $0.tool == tool } ?? free.first).map { ($0.tool, $0.advice.accountId) }
  }

  public static func request(from origin: Session, to target: Target, account: String?, model: String?, effort: String?, text: String) -> CreateSession {
    let same = target.id == self.target(of: origin)
    return CreateSession(
      accountId: target.account == nil ? nil : account, assistant: target.assistant, continues: origin.id, cwd: origin.cwd, effort: effort, kind: target.kind,
      model: model, permissionMode: same ? origin.permissionMode : nil, prompt: text.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  // MARK: Texte modifié

  /// Ce qui est gardé sur l'appareil : le texte, avec la reprise qu'il modifie.
  public static func saved(_ text: String, of recap: Recap) -> String { "\(recap.createdAtMs ?? 0)\n\(text)" }

  /// La modification gardée, sauf si une reprise plus neuve l'a remplacée.
  public static func text(of recap: Recap, saved: String?) -> String {
    let stamp = "\(recap.createdAtMs ?? 0)\n"
    if let saved, saved.hasPrefix(stamp) { return String(saved.dropFirst(stamp.count)) }
    return recap.text ?? ""
  }

  // MARK: Liens

  /// « Suite de « nom » », tant que l'origine est ouverte.
  public static func origin(of session: Session, in sessions: [Session]) -> (words: String, id: String)? {
    guard let found = sessions.first(where: { $0.id == session.continues }) else { return nil }
    return (tr("Suite de «\u{a0}\(found.name)\u{a0}»"), found.id)
  }

  /// La plus récente de celles qui la continuent.
  public static func followUp(of session: Session, in sessions: [Session]) -> (words: String, id: String)? {
    guard let found = sessions.filter({ $0.continues == session.id }).max(by: { $0.createdAtMs < $1.createdAtMs }) else { return nil }
    return (tr("Continuée dans «\u{a0}\(found.name)\u{a0}»"), found.id)
  }
}

/// Une conversation longue pèse à chaque message : Merja propose d'en sortir.
public struct LongTalk: Hashable, Sendable {
  /// Seuil propre à Merja, le même que sur le Mac.
  public static let threshold = 150_000
  public static var title: String { tr("Poids de la conversation") }
  public static var busy: String { tr("Disponible dès que l’agent aura fini.") }

  public enum Command: String, CaseIterable, Sendable {
    case clear = "/clear"
    case compact = "/compact"

    public var title: String { self == .clear ? tr("Repartir à neuf") : tr("Résumer et continuer") }
    public var body: String {
      self == .clear ? tr("Pour un nouveau sujet. L’ancienne conversation se retrouve avec /resume.") : tr("Pour le même sujet. L’agent garde l’essentiel.")
    }
  }

  public var tokens: Int
  public var isCold: Bool

  /// `settled` : la mesure au moment où une commande est partie, qui ne vaut plus.
  public init?(_ usage: SessionUsage?, settled: Int? = nil, nowMs: Int) {
    guard let usage, let tokens = usage.contextTokens, tokens >= Self.threshold, tokens != settled else { return nil }
    self.tokens = tokens
    isCold = usage.cacheExpiresAtMs.map { $0 < nowMs } ?? false
  }

  public var pill: String { tr("\(Format.count(tokens)) tokens par message") }

  public var explanation: String {
    isCold
      ? tr("Le cache s’est effacé pendant la pause : le prochain message fera relire \(Format.count(tokens)) tokens au plein tarif.")
      : tr("La conversation est longue : chaque message fait relire \(Format.count(tokens)) tokens à l’agent.")
  }
}

extension QueuedMessage {
  /// La demande de reprise est à Merja : ni à modifier, ni à envoyer à la main, seulement à retirer.
  public var isSendable: Bool { !recap }
  public var isRewritable: Bool { !recap && !resume }
}

extension SessionTopic {
  public static var heading: String { tr("Cette demande porte sur autre chose") }
  /// Assez long pour dépasser trois lignes d'un iPhone : de quoi proposer de tout lire.
  public var isLong: Bool { request.count > 110 || request.split(separator: "\n", omittingEmptySubsequences: false).count > 3 }
}

extension MerjaAPI {
  /// La reprise à montrer. `flagged` : `Session.recap`. Une lecture manquée garde ce qui était connu.
  public func carried(_ id: String, capable: Bool, flagged: Bool, known: Recap?) async -> Recap? {
    guard capable, flagged else { return nil }
    do {
      let found = try await recap(id)
      return found.state == RecapState.none ? nil : found
    } catch { return known }
  }

  /// La carte à montrer. `flagged` : `Session.topic`.
  public func proposed(_ id: String, capable: Bool, flagged: Bool, known: SessionTopic?) async -> SessionTopic? {
    guard capable, flagged else { return nil }
    do { return try await topic(id).topic } catch { return known }
  }
}
