import Foundation

/// Ce qu'une session offre en plus de son terminal.
public enum Conversing: Hashable, Sendable {
  case open
  /// Un agent tient le terminal, mais sa conversation ne se lit pas : la raison est dite.
  case blocked(ChatAccess)
  /// Rien à proposer : le terminal seul, sans bouton.
  case never
}

extension Session {
  /// Agent reconnu dans un terminal, lancé à la main ou par un autre programme, y compris là où l'outil de
  /// la session est quitté. Ni changement de compte, ni retour en arrière : la session ne lui appartient pas.
  public var visitor: LiveAgent? { kind == .shell || toolLeft ? agent : nil }

  /// - Parameter assistants: le serveur annonce `chat.assistants`.
  public func conversing(assistants: Bool) -> Conversing {
    if let agent { return agent.chat == .available ? .open : .blocked(agent.chat) }
    return switch kind {
    case .claude, .codex: .open
    // Interrompue ou quittée, sa conversation reste lisible.
    case .assistant: assistants && (assistant == "vibe" || assistant == "gemini") ? .open : .never
    case .shell, .unknown: .never
    }
  }

  /// - Parameter chosen: le dernier choix fait pour cette session, `true` pour le terminal.
  public func showsTerminal(chosen: Bool?, assistants: Bool) -> Bool {
    guard conversing(assistants: assistants) == .open else { return true }
    // Un terminal reste un terminal tant que rien d'autre n'a été demandé.
    return chosen ?? (kind == .shell)
  }

  /// Qui tient la session : l'agent reconnu d'abord, sinon l'outil avec lequel elle a été ouverte.
  public var toolName: String { agent?.name ?? assistant?.capitalized ?? kind.toolName }

  public func toolLabel(_ assistants: [Assistant]?) -> String {
    if let agent { return agent.name }
    if let assistant { return assistants?.first { $0.id == assistant }?.name ?? assistant.capitalized }
    return kind.toolName
  }

  /// Le même, suivi du compte d'un agent reconnu quand il y en a plusieurs pour son outil.
  public func toolAndAccount(_ assistants: [Assistant]?, _ accounts: Accounts?) -> String {
    guard visitor != nil, let accounts, let account = accounts.account(of: self),
      accounts.accounts.filter({ $0.tool == account.tool }).count > 1
    else { return toolLabel(assistants) }
    return Format.joined([toolLabel(assistants), account.shownName])
  }
}

extension ChatAccess {
  /// Pourquoi la conversation est grisée.
  public var why: String? {
    switch self {
    case .available: nil
    case .pending: tr("La conversation apparaîtra dès le premier échange.")
    case .ambiguous: tr("Plusieurs conversations peuvent être celle de ce terminal, Merja ne devine pas.")
    case .unsupported: tr("Cet outil ne garde pas de journal que Merja sache lire.")
    case .unknown: tr("Cette version de Merja ne sait pas lire cette conversation.")
    }
  }
}

/// Conversation ou terminal, retenu session par session. Les plus anciens choix s'effacent.
public struct PaneChoices: Codable, Hashable, Sendable {
  public static let most = 100

  private struct Choice: Codable, Hashable, Sendable {
    var session: String
    var terminal: Bool
  }
  /// Du plus ancien au plus récent.
  private var kept: [Choice] = []

  public init() {}
  public init(saved: Data?) { self = saved.flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? Self() }
  public var saved: Data? { try? JSONEncoder().encode(self) }

  public subscript(session: String) -> Bool? {
    get { kept.last { $0.session == session }?.terminal }
    set {
      kept.removeAll { $0.session == session }
      if let newValue { kept.append(Choice(session: session, terminal: newValue)) }
      if kept.count > Self.most { kept.removeFirst(kept.count - Self.most) }
    }
  }
}
