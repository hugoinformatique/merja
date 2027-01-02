import Foundation

/// Un outil dont le départ se lit, et son compte s'il en a.
public struct Weighed: Hashable, Identifiable, Sendable {
  public var tool: String
  public var account: String?
  public var name: String
  public var id: String { "\(tool):\(account ?? "")" }
  var query: [String: String] {
    var query = ["tool": tool]
    query["account_id"] = account
    return query
  }

  /// Les comptes connectés, puis les autres outils installés qui savent dire leur poids.
  public static func all(_ accounts: [Account], _ assistants: [Assistant]) -> [Weighed] {
    let own = accounts.filter { $0.login == .loggedIn }.map { account in
      let kind = account.tool == .codex ? "Codex" : "Claude Code"
      return Weighed(tool: account.tool.rawValue, account: account.id, name: account.label == kind ? kind : Format.joined([kind, account.label]))
    }
    return own + assistants.filter { $0.installed && $0.weighs }.map { Weighed(tool: $0.id, name: $0.name) }
  }

  /// À l'ouverture : l'outil de la dernière session de ce projet, sinon le premier.
  public static func usual(_ choices: [Weighed], _ sessions: [Session]) -> Weighed? {
    let recent = sessions.sorted { ($0.lastActivityMs ?? 0) > ($1.lastActivityMs ?? 0) }
    let found = recent.lazy.compactMap { session in
      choices.first { $0.account.map { $0 == session.accountId } ?? ($0.tool == session.assistant) }
    }
    return found.first ?? choices.first
  }
}

/// Le poids de départ mis en mots. Les mêmes que sur le Mac.
public enum WeightWords {
  public static var title: String { tr("Au départ d’une session") }
  public static var about: String { tr("Consignes, skills et serveurs MCP sont relus à chaque message. Mesurez ce qu’ils pèsent dans ce projet, sans rien dépenser.") }
  public static var scope: String { tr("Une coupure vaut pour les prochaines sessions de ce projet ouvertes avec Merja. Vos réglages ne changent pas.") }

  public static func kind(_ kind: WeightKind) -> String {
    switch kind {
    case .system: tr("Consignes de l’outil")
    case .tools: tr("Outils intégrés")
    case .instructions: tr("Vos consignes")
    case .skills: tr("Skills")
    case .mcp: tr("Serveurs MCP")
    case .other, .unknown: tr("Non détaillé")
    }
  }

  /// « 3,9 k », « environ 3,9 k » ou « inconnu ».
  public static func amount(_ amount: WeightAmount?) -> String {
    guard let amount else { return tr("inconnu") }
    return amount.source == .measured ? Format.count(amount.tokens) : tr("environ \(Format.count(amount.tokens))")
  }

  public static func total(_ amount: WeightAmount) -> String { Format.opening(tr("\(self.amount(amount)) tokens avant tout travail")) }

  /// Pourquoi il n'y a pas de somme.
  public static func missing(_ weight: Weight, _ name: String) -> String {
    if weight.state == .needsSession { return tr("\(name) ne donne son poids qu’après une session dans ce projet.") }
    return weight.measuredAtMs == nil ? about : tr("Une coupure a changé depuis la mesure.")
  }

  public static func facts(_ weight: Weight, now: Date = .now) -> String {
    var said: [String] = []
    if let at = weight.measuredAtMs { said.append(tr("Mesuré \(Format.when(ms: at, now: now))")) }
    if let first = weight.first { said.append(tr("Dernière session : \(Format.count(first.tokens)) tokens à sa première réponse, \(Format.when(ms: first.atMs, now: now))")) }
    return said.joined(separator: ". ")
  }

  public static func count(_ part: WeightPart) -> String? {
    guard !part.items.isEmpty else { return nil }
    let cut = part.items.count { $0.off }
    let all = Format.plural(part.items.count, "élément", "éléments")
    return cut == 0 ? all : Format.joined([all, Format.plural(cut, "coupé", "coupés")])
  }

  /// Ce qu'on sait d'un élément, sous son nom. Deux consignes portent souvent le même : leur chemin les distingue.
  public static func note(_ item: WeightItem, _ sessions: Int?, in kind: WeightKind) -> String? {
    if kind == .instructions { return item.path }
    if item.off { return tr("Coupé pour ce projet") }
    if item.advice == .duplicate { return tr("Présent dans deux dossiers") }
    // Ce qui ne se coupe pas ne se juge pas.
    guard item.canCut, let used = item.used, let sessions, sessions > 0 else { return nil }
    let all = Format.plural(sessions, "session", "sessions")
    return used == 0 ? tr("Jamais utilisé en \(all)") : tr("Utilisé dans \(Format.plural(used, "session", "sessions")) sur \(sessions)")
  }

  public static func neverUsed(_ item: WeightItem, _ sessions: Int) -> String {
    tr("« \(item.name) » n’a servi dans aucune des \(sessions) dernières sessions : \(amount(item.amount)) tokens à chaque départ.")
  }
}

extension Weight {
  /// De la plus lourde à la plus légère, puis ce que l'outil ne détaille pas. Une part vide ne dit rien.
  public var shown: [WeightPart] {
    let full = parts.filter { part in
      part.items.contains { $0.off } || (part.amount?.tokens ?? (part.items.isEmpty ? 0 : 1)) > 0
    }
    let weights = full.sorted { ($0.amount?.tokens ?? 0) > ($1.amount?.tokens ?? 0) }
    return weights.filter { $0.kind != .other } + weights.filter { $0.kind == .other }
  }

  /// Ce qui peut être coupé sans regret, le plus lourd d'abord.
  public var unused: [(kind: WeightKind, item: WeightItem)] {
    let all = parts.flatMap { part in part.items.map { (kind: part.kind, item: $0) } }
    return all.filter { $0.item.advice == .neverUsed && $0.item.canCut && !$0.item.off }.sorted { ($0.item.amount?.tokens ?? 0) > ($1.item.amount?.tokens ?? 0) }
  }

  /// La liste complète des coupures, avec ce changement.
  public func cuts(_ kind: WeightKind, _ name: String, off: Bool) -> SetCuts {
    func names(_ of: WeightKind) -> [String] {
      let known = parts.filter { $0.kind == of }.flatMap(\.items).filter { $0.off && !(of == kind && $0.name == name) }.map(\.name)
      return of == kind && off ? known + [name] : known
    }
    return SetCuts(accountId: accountId, mcp: names(.mcp), skills: names(.skills), tool: tool)
  }
}

extension WeightItem { public var key: String { path ?? name } }
