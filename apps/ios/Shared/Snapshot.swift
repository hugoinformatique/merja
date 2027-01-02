import Foundation
import MerjaKit

/// Dernier état lu par l'app, pour les widgets et les raccourcis quand le serveur ne répond pas.
nonisolated enum Snapshot {
  static var live: Live? {
    get { Vault.shared.data(forKey: "lastLive").flatMap { try? MerjaAPI.decode(from: $0) } }
    set { Vault.shared.set(try? JSONEncoder().encode(newValue), forKey: "lastLive") }
  }

  /// Le nom du worktree de chaque session, par serveur : la montre s'en sert pour les sessions au repos.
  static func folders(_ server: String) -> [String: String] {
    Vault.shared.data(forKey: "folders.\(server)").flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
  }

  static func setFolders(_ folders: [String: String], _ server: String) {
    Vault.shared.set(try? JSONEncoder().encode(folders), forKey: "folders.\(server)")
  }

  static var quotas: [Quota] {
    get { Vault.shared.data(forKey: "lastQuotas").flatMap { try? JSONDecoder().decode([Quota].self, from: $0) } ?? [] }
    set { Vault.shared.set(try? JSONEncoder().encode(newValue), forKey: "lastQuotas") }
  }
}

/// Ce qui reste à un compte, prêt à dessiner.
nonisolated struct Quota: Codable, Hashable, Sendable, Identifiable {
  struct Window: Codable, Hashable, Sendable {
    var minutes: Int
    var used: Double
    var resetsAtMs: Int?
    var name: String { minutes == Advisor.fiveHours ? tr("5 heures") : tr("7 jours") }
    var short: String { minutes == Advisor.fiveHours ? tr("5 h") : tr("7 j") }
    var rest: Double { max(0, 100 - used) }
  }

  var id: String
  var name: String
  var tool: ToolId
  var windows: [Window]
  var advised: Bool

  /// La fenêtre qui arrêtera le compte la première.
  var tightest: Window? { windows.min { $0.rest < $1.rest } }

  static func read(_ accounts: Accounts, _ usage: Usage, advised: Set<String>, nowMs: Int) -> [Quota] {
    let connected = accounts.accounts.filter { $0.login != .loggedOut }
    return connected.map { account in
      let windows = Advisor.reading(usage.accounts.first { $0.accountId == account.id }, nowMs: nowMs)
        .map { Window(minutes: $0.minutes, used: $0.used, resetsAtMs: $0.resetsAtMs) }
      let isAlone = connected.count { $0.tool == account.tool } == 1
      let name = isAlone ? account.tool.name : account.shownName
      return Quota(id: account.id, name: name, tool: account.tool, windows: windows, advised: advised.contains(account.id))
    }
  }
}
