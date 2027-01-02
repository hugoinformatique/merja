import Foundation

/// Les tâches programmées dites avec les mots de l'app Mac, et le calcul de leur prochain passage.
public enum Planning {
  public static let week: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
  public static var dayNames: [String] { [tr("lundi"), tr("mardi"), tr("mercredi"), tr("jeudi"), tr("vendredi"), tr("samedi"), tr("dimanche")] }

  public static func hour(ms: Int, zone: TimeZone = .current) -> String { Format.clock(Format.date(ms: ms), zone) }

  /// « 3 janvier », « 1er mars 2028 ».
  public static func day(ms: Int, now: Date = .now, zone: TimeZone = .current) -> String {
    let calendar = Format.calendar(zone)
    let date = Format.date(ms: ms)
    let parts = calendar.dateComponents([.day, .month, .year], from: date)
    let sameYear = parts.year == calendar.component(.year, from: now)
    if Tongue.current != .fr { return Format.text(date, fr: "", en: sameYear ? "MMMMd" : "yMMMMd", zone) }
    let year = sameYear ? "" : " \(parts.year ?? 0)"
    return "\(Format.ordinal(parts.day ?? 0)) \(DayReport.months[(parts.month ?? 1) - 1])\(year)"
  }

  /// « aujourd’hui à 09:00 », « demain à 09:00 », « le vendredi 1er janvier à 09:00 ».
  public static func moment(ms: Int, now: Date = .now, zone: TimeZone = .current) -> String {
    let calendar = Format.calendar(zone)
    let date = Format.date(ms: ms)
    let at = hour(ms: ms, zone: zone)
    return switch Format.days(from: now, to: date, calendar) {
    case 0: tr("aujourd’hui à \(at)")
    case 1: tr("demain à \(at)")
    case -1: tr("hier à \(at)")
    default: tr("le \(DayReport.weekdays[calendar.component(.weekday, from: date) - 1]) \(day(ms: ms, now: now, zone: zone)) à \(at)")
    }
  }

  /// « tous les jours à 09:00 », « le lundi et le jeudi à 18:30 », « le 1er du mois à 08:00 ».
  public static func text(_ rhythm: Rhythm, now: Date = .now, zone: TimeZone = .current) -> String {
    switch rhythm {
    case .once(let once):
      return tr("une fois le \(day(ms: once.atMs, now: now, zone: zone)) à \(hour(ms: once.atMs, zone: zone))")
    case .monthly(let monthly):
      return tr("le \(Format.ordinal(monthly.day)) du mois à \(Format.clock(monthly.at))")
    case .weekly(let weekly):
      let chosen = week.filter(weekly.days.contains)
      let at = Format.clock(weekly.at)
      if chosen.count == 7 { return tr("tous les jours à \(at)") }
      if chosen.count == 5, chosen.last == .friday { return tr("du lundi au vendredi à \(at)") }
      return tr("\(Format.list(chosen.map { tr("le \(dayNames[week.firstIndex(of: $0) ?? 0])") })) à \(at)")
    case .unknown: return tr("rythme indisponible")
    }
  }

  /// Premier passage après `now`, à l'heure de ce fuseau. `nil` s'il n'y en a pas.
  public static func next(_ rhythm: Rhythm, now: Date = .now, zone: TimeZone = .current) -> Int? {
    let calendar = Format.calendar(zone)
    let at: String
    switch rhythm {
    case .once(let once): return once.atMs > Format.ms(now) ? once.atMs : nil
    case .weekly(let weekly): at = weekly.at
    case .monthly(let monthly): at = monthly.at
    case .unknown: return nil
    }
    let time = at.split(separator: ":").compactMap { Int($0) }
    guard time.count == 2 else { return nil }
    let start = calendar.startOfDay(for: now)
    for ahead in 0..<70 {
      guard let date = calendar.date(byAdding: .day, value: ahead, to: start) else { continue }
      let wanted: Bool
      switch rhythm {
      case .weekly(let weekly):
        wanted = weekly.days.contains(week[(calendar.component(.weekday, from: date) + 5) % 7])
      case .monthly(let monthly):
        // Un mois plus court passe son dernier jour.
        let length = calendar.range(of: .day, in: .month, for: date)?.count ?? 31
        wanted = calendar.component(.day, from: date) == min(monthly.day, length)
      default: wanted = false
      }
      if wanted, let found = calendar.date(bySettingHour: time[0], minute: time[1], second: 0, of: date), found > now { return Format.ms(found) }
    }
    return nil
  }

  private static var outcomes: [RoutineOutcome: String] {
    [
    .running: tr("En cours"), .waiting: tr("Attend votre réponse"), .done: tr("Terminé"), .failed: tr("Échec"),
    .limited: tr("Limite du compte atteinte, la demande repartira à son retour"), .skipped: tr("Passage manqué"),
    ]
  }

  private static var reasons: [String: String] {
    [
    "server_off": tr("le serveur était éteint"),
    "still_running": tr("le passage précédent durait encore"),
    "agent_restarted": tr("l’agent a redémarré pendant le lancement"),
    "session_closed": tr("la session a été fermée avant la fin"),
    "session_interrupted": tr("la session a été interrompue"),
    "tool_closed": tr("l’outil s’est fermé avant la fin"),
    "tool_too_old": tr("l’outil est trop ancien"),
    "send_failed": tr("la demande n’a pas pu être envoyée"),
    "stopped": tr("l’outil a été arrêté à la main"),
    "not_sent": tr("l’outil n’a rien reçu"),
    "tool_error": tr("le tour s’est terminé sur une erreur"),
    "tool_not_installed": tr("l’outil n’est pas installé"),
    "tool_updating": tr("l’outil était en cours de mise à jour"),
    "account_not_found": tr("le compte a été retiré"),
    "folder_not_found": tr("le dossier n’existe plus"),
    "branch_in_use": tr("la branche de la copie est ouverte ailleurs"),
    ]
  }

  /// La raison d'un passage, même pour un code que cette app ne connaît pas.
  public static func reason(_ code: String) -> String {
    reasons[code] ?? Failure.words(code)?.0 ?? tr("cause non précisée, code \(code)")
  }

  /// Ce qu'un passage a donné, avec sa raison.
  public static func outcome(_ run: RoutineRun) -> String {
    let said = outcomes[run.outcome] ?? tr("État indisponible")
    return run.reason.map { tr("\(said) : \(reason($0))") } ?? said
  }
}

extension Routine {
  /// Les réglages d'une tâche existante, tels que l'agent les attend.
  public var settings: RoutineSettings {
    RoutineSettings(accountId: accountId, copy: copy, cwd: cwd, enabled: enabled, kind: kind, name: name, rhythm: rhythm, text: text, timezone: timezone)
  }
}
