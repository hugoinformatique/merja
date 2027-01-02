import Foundation

extension Account {
  /// Le nom sous lequel l'app désigne ce compte.
  /// Le compte d'origine porte le nom de l'outil tant qu'on ne l'a pas renommé : il se dit « Principal ».
  public var shownName: String { `default` && label == tool.name ? tr("Principal") : label }
  /// Un compte d'origine est celui de la CLI : Merja ne l'oublie pas.
  public var canForget: Bool { !`default` }
}

extension DetectedAccount {
  /// Ajouter un dossier repéré : ses champs tels quels.
  public var adoption: AddAccount { AddAccount(configDir: configDir, label: label, tool: tool) }
}

extension Accounts {
  /// Compte dont une session se sert. Un agent reconnu dans un terminal a le sien, ou aucun que Merja
  /// connaisse ; les autres sessions prennent par défaut celui de la CLI.
  public func account(of session: Session) -> Account? {
    if let visitor = session.visitor { return accounts.first { $0.id == visitor.accountId } }
    return accounts.first { account in session.accountId.map { $0 == account.id } ?? (account.tool.rawValue == session.kind.rawValue && account.default) }
  }
}

extension Advisor {
  /// Ce qui est choisi à l'écran : le choix de la personne tant qu'il existe, sinon le compte conseillé.
  /// Des chiffres qui arrivent ne déplacent jamais un choix déjà fait.
  public static func selection(picked: String?, advised: String?, among accounts: [Account]) -> String? {
    if let picked, accounts.contains(where: { $0.id == picked }) { return picked }
    return advised ?? accounts.first { $0.default }?.id ?? accounts.first?.id
  }

  /// Quand une fenêtre se renouvelle. Une fenêtre absente est dite inconnue, jamais vide ni pleine.
  public static func renewal(resetsAtMs: Int?, renewed: Bool, now: Date = .now, zone: TimeZone = .current) -> String {
    if renewed { return tr("vient de se renouveler") }
    return resetsAtMs.map { tr("se renouvelle \(Format.when(ms: $0, now: now, zone: zone))") } ?? tr("renouvellement inconnu")
  }
}

extension Advisor.Advice {
  /// Vrai quand le classement repose sur des chiffres : sans eux, rien n'est « conseillé ».
  public var informed: Bool { if case .unknown = reason { false } else if case .blocked = reason { false } else { true } }

  /// Pourquoi ce compte, en une phrase.
  public func words(now: Date = .now, zone: TimeZone = .current) -> String {
    let others = tr("Les autres comptes sont à leur limite")
    return switch reason {
    case .blocked(let until): until.map { tr("À sa limite, de retour \(Format.when(ms: $0, now: now, zone: zone))") } ?? tr("À sa limite, retour à une heure inconnue")
    case .expiring(let minutes, let at, let rest):
      minutes == Advisor.fiveHours
        ? tr("\(Format.percent(rest)) seraient perdus dans \(Format.delay(ms: at - Format.ms(now)))")
        : tr("\(Format.percent(rest)) sur 7 jours seraient perdus dans \(Format.delay(ms: at - Format.ms(now)))")
    case .unknown: only ? others : tr("Limites encore inconnues")
    case .room(let rest): only ? others : tr("Le plus de marge, reste \(Format.percent(rest))")
    case .least(let rest): only ? others : tr("Presque plein, reste \(Format.percent(rest))")
    }
  }
}

extension Format {
  /// « 50 min », « 4 h 05 », « 2 j 3 h ».
  public static func delay(ms: Int) -> String {
    let minutes = max(1, Int((Double(ms) / 60_000).rounded()))
    if minutes < 60 { return tr("\(minutes) min") }
    let hours = minutes / 60
    if hours < 24 { return tr("\(hours) h \(two(minutes % 60))") }
    return tr("\(hours / 24) j \(hours % 24) h")
  }
}
