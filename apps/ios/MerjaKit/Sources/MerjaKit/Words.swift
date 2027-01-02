import Foundation

extension SessionKind {
  public var toolName: String {
    switch self {
    case .claude: "Claude Code"
    case .codex: "Codex"
    case .shell: tr("Terminal")
    case .assistant, .unknown: tr("Outil IA")
    }
  }
  /// Claude Code et Codex se suivent en conversation ; le reste, dans un terminal.
  public var talks: Bool { self == .claude || self == .codex }
}

extension ToolId {
  public var name: String { self == .codex ? "Codex" : "Claude Code" }
}

extension ToolAction {
  /// Ce que fait l'agent, au présent. Suivi du fichier ou de la commande quand il est connu.
  public var doing: String {
    switch self {
    case .command: tr("Lance une commande")
    case .read: tr("Lit")
    case .edit: tr("Modifie")
    case .search: tr("Cherche")
    case .web: tr("Consulte le web")
    case .agent: tr("Confie à un sous-agent")
    case .tasks: tr("Met sa liste à jour")
    case .question: tr("Pose une question")
    case .plan: tr("Propose un plan")
    case .mcp: tr("Utilise un outil MCP")
    case .other, .unknown: tr("Utilise un outil")
    }
  }

  /// Le geste et son objet, en une phrase entière.
  func doing(to subject: String) -> String {
    switch self {
    case .command: tr("Lance une commande \(subject)")
    case .read: tr("Lit \(subject)")
    case .edit: tr("Modifie \(subject)")
    case .search: tr("Cherche \(subject)")
    case .web: tr("Consulte le web \(subject)")
    case .agent: tr("Confie à un sous-agent \(subject)")
    case .tasks: tr("Met sa liste à jour \(subject)")
    case .question: tr("Pose une question \(subject)")
    case .plan: tr("Propose un plan \(subject)")
    case .mcp: tr("Utilise un outil MCP \(subject)")
    case .other, .unknown: tr("Utilise un outil \(subject)")
    }
  }

  /// Un seul mot, pour une étape déjà faite.
  public var noun: String {
    switch self {
    case .command: tr("Commande")
    case .read: tr("Lecture")
    case .edit: tr("Modification")
    case .search: tr("Recherche")
    case .web: tr("Page web")
    case .agent: tr("Sous-agent")
    case .tasks: tr("Liste de tâches")
    case .question: tr("Question")
    case .plan: tr("Plan")
    case .mcp: tr("Outil MCP")
    case .other, .unknown: tr("Outil")
    }
  }

  public var ask: String {
    switch self {
    case .command: tr("Lancer cette commande ?")
    case .read: tr("Lire ce fichier ?")
    case .edit: tr("Appliquer cette modification ?")
    case .search: tr("Lancer cette recherche ?")
    case .web: tr("Ouvrir cette page ?")
    case .agent: tr("Lancer ce sous-agent ?")
    case .tasks: tr("Modifier la liste de tâches ?")
    case .question: tr("Autoriser cette question ?")
    case .plan: tr("Suivre ce plan ?")
    case .mcp: tr("Utiliser cet outil MCP ?")
    case .other, .unknown: tr("Utiliser cet outil ?")
    }
  }

  public var symbol: String {
    switch self {
    case .command: "terminal"
    case .read: "doc.text"
    case .edit: "pencil"
    case .search: "magnifyingglass"
    case .web: "globe"
    case .agent: "person.2"
    case .tasks: "checklist"
    case .question: "questionmark"
    case .plan: "list.bullet.rectangle"
    case .mcp: "puzzlepiece.extension"
    case .other, .unknown: "wrench.and.screwdriver"
    }
  }
}

/// Ce que l'on décide : un geste, un plan ou un dossier n'emploient pas les mêmes mots.
public enum Matter: Sendable { case action, plan, folder }

extension ChoiceEffect {
  public func label(_ matter: Matter = .action) -> String {
    switch (matter, self) {
    case (_, .unknown): tr("Choisir")
    case (.action, .allowOnce): tr("Autoriser")
    case (.action, .allowSession): tr("Autoriser pour cette session")
    case (.action, .allowAlways): tr("Toujours autoriser")
    case (.action, .acceptEdits): tr("Autoriser toutes les modifications")
    case (.action, .deny): tr("Refuser")
    case (.plan, .acceptEdits): tr("Suivre sans redemander")
    case (.plan, .deny): tr("Continuer à en discuter")
    case (.plan, _): tr("Suivre ce plan")
    case (.folder, .allowAlways): tr("Approuver tous les dossiers")
    case (.folder, .deny): tr("Ne pas ouvrir")
    case (.folder, _): tr("Approuver ce dossier")
    }
  }

  /// Deux mots au plus, pour un bouton de la Dynamic Island.
  public func short(_ matter: Matter = .action) -> String {
    switch (matter, self) {
    case (.action, .allowOnce): tr("Autoriser")
    case (.plan, .allowOnce), (.plan, .allowSession), (.plan, .allowAlways): tr("Suivre")
    case (.folder, .allowOnce), (.folder, .allowSession): tr("Approuver")
    case (.plan, .deny): tr("En discuter")
    case (_, .deny): tr("Refuser")
    default: label(matter)
    }
  }

  public var allows: Bool { self != .deny && self != .unknown }
}

extension [ApprovalChoice] {
  /// Le oui le plus prudent : une fois, puis la session.
  public var approval: ApprovalChoice? {
    first { $0.effect == .allowOnce } ?? first { $0.effect == .allowSession } ?? first { $0.effect.allows }
  }
  public var refusal: ApprovalChoice? { first { $0.effect == .deny } }
}

extension LiveStep {
  public var sentence: String { text.map { action.doing(to: $0) } ?? action.doing }
}

extension LiveLine {
  public var toolName: String { kind.toolName }
}

extension LiveAskContent {
  public var matter: Matter {
    switch self {
    case .plan: .plan
    case .folder: .folder
    default: .action
    }
  }

  /// La question, en une ligne.
  public var title: String {
    switch self {
    case .approval(let ask): ask.title ?? ask.action.ask
    case .question(let ask): ask.text
    case .folder: tr("Travailler dans ce dossier ?")
    case .plan: tr("Suivre ce plan ?")
    case .unknown: tr("Une réponse est attendue")
    }
  }

  /// Ce sur quoi porte la demande : commande, fichier, début du plan.
  public var subject: String? {
    switch self {
    case .approval(let ask): ask.subject
    case .folder(let ask): ask.path
    case .plan(let ask): ask.excerpt
    case .question, .unknown: nil
    }
  }

  public var symbol: String {
    switch self {
    case .approval(let ask): ask.action.symbol
    case .question, .unknown: "questionmark"
    case .folder: "folder"
    case .plan: "list.bullet.rectangle"
    }
  }

  /// La demande ne tient pas en entier : on ne l'approuve pas sans la lire dans l'app.
  public var isPartial: Bool {
    switch self {
    case .approval(let ask): ask.partial
    case .question(let ask): ask.partial
    case .plan(let ask): ask.partial
    case .folder: false
    case .unknown: true
    }
  }

  /// Y répondre peut laisser agir l'agent. Une question, elle, n'autorise rien.
  public var isApproval: Bool {
    switch self {
    case .approval, .folder, .plan: true
    case .question, .unknown: false
    }
  }

  public var choices: [ApprovalChoice] {
    switch self {
    case .approval(let ask): ask.choices
    case .folder(let ask): ask.choices
    case .plan(let ask): ask.choices
    case .question, .unknown: []
    }
  }
}

/// Une réponse prête à partir, présentée comme un bouton.
public struct QuickReply: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  public var label: String
  public var allows: Bool
  public var reply: ChatReply

  public init(id: String, label: String, allows: Bool, reply: ChatReply) {
    (self.id, self.label, self.allows, self.reply) = (id, label, allows, reply)
  }
}

extension LiveAsk {
  /// Réponses possibles sans ouvrir l'app, la principale d'abord. Vide quand il faut d'abord lire.
  public var quickReplies: [QuickReply] {
    guard !content.isPartial else { return [] }
    if case .question(let ask) = content {
      return ask.options.enumerated().map { index, option in
        QuickReply(id: "option-\(index)", label: option, allows: true, reply: .answers(.init(answers: [ask.id: [option]])))
      }
    }
    return [content.choices.approval, content.choices.refusal].compactMap(\.self).map(quick)
  }

  /// Les mêmes, moins celles qui autorisent quand Face ID est demandé d'abord : seule l'app sait le demander.
  public func quickReplies(guarded: Bool) -> [QuickReply] { guarded && content.isApproval ? [] : quickReplies }

  private func quick(_ choice: ApprovalChoice) -> QuickReply {
    QuickReply(id: choice.id, label: choice.effect.short(content.matter), allows: choice.effect.allows, reply: .choice(.init(id: choice.id)))
  }

  /// La place d'une petite surface, en caractères.
  public struct Room: Sendable {
    var lines: Int
    var width: Int
    var title: Int
    var buttons: Int

    /// L'île dépliée et l'écran verrouillé : 160 points de haut, pas un de plus.
    public static let island = Room(lines: 2, width: 42, title: 80, buttons: 4)
    public static let widget = Room(lines: 1, width: 40, title: 56, buttons: 2)
  }

  /// Les réponses permises sur cette surface. Ce qui y serait coupé ne s'autorise pas sans être lu en entier :
  /// il ne reste alors que le refus, à côté du lien vers l'app. De même quand l'utilisateur veut Face ID
  /// avant d'autoriser (`guarded`) : seule l'app peut le demander.
  public func replies(on room: Room, guarded: Bool) -> (buttons: [QuickReply], mustRead: Bool) {
    let all = quickReplies(guarded: guarded)
    let used = (content.subject ?? "").split(separator: "\n", omittingEmptySubsequences: false)
      .reduce(0) { $0 + max(1, ($1.count + room.width - 1) / room.width) }
    let fits = !all.isEmpty && all.count <= room.buttons && used <= room.lines && all.allSatisfy { $0.label.count <= 26 }
      && content.title.count <= (all.count > 2 ? room.title / 2 : room.title)
    return fits ? (all, false) : ([content.choices.refusal].compactMap(\.self).map(quick), true)
  }
}

extension Live {
  /// La session dont parle une notification, qui n'en donne que le nom. Deux sessions peuvent le partager :
  /// celle qui vient de finir passe devant. `sure` : c'est elle à coup sûr, on peut lui écrire sans ouvrir l'app.
  public func told(_ name: String) -> (line: LiveLine, sure: Bool)? {
    let same = lines.filter { $0.name == name }
    let done = same.filter { $0.mood == .done }
    guard let line = done.max(by: { $0.sinceMs < $1.sinceMs }) ?? same.first else { return nil }
    return (line, same.count == 1 || done.count == 1)
  }

  /// L'état du serveur en quelques mots.
  public var headline: String {
    if waiting > 0 { return tr(waiting, one: "Une réponse est attendue", many: "\(waiting) réponses sont attendues") }
    if working > 0 { return tr(working, one: "Un agent au travail", many: "\(working) agents au travail") }
    if lines.contains(where: { $0.mood == .limited }) { return tr("Une limite est atteinte") }
    return lines.contains { $0.mood == .done } ? tr("Travail terminé") : tr("Aucun agent au travail")
  }

  public var isQuiet: Bool { waiting == 0 && working == 0 }

  /// La ligne qui compte : celle de la demande, sinon la première.
  public var leading: LiveLine? { ask.flatMap { ask in lines.first { $0.session == ask.session } } ?? lines.first }
}
