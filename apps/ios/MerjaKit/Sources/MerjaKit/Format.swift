import Foundation

/// Nombres, durées et dates, écrits comme dans l'app Mac.
public enum Format {
  /// « 8 s », « 1 min 12 », « 2 h 05 ».
  public static func lasting(ms: Int) -> String {
    let seconds = max(0, Int((Double(ms) / 1000).rounded()))
    if seconds < 60 { return tr("\(seconds) s") }
    let minutes = seconds / 60
    if minutes < 60 { return tr("\(minutes) min \(two(seconds % 60))") }
    return tr("\(minutes / 60) h \(two(minutes % 60))")
  }

  static func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }

  /// Des dixièmes écrits avec la marque décimale de la langue : « 1,2 », « 1.2 ».
  private static func decimal(_ tenths: Int) -> String {
    tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10)\(Tongue.current == .fr ? "," : ".")\(tenths % 10)"
  }

  /// « 940 », « 388 k », « 1,2 M ». Une décimale sous 10, aucune au-delà.
  public static func count(_ value: Int) -> String {
    func scaled(_ size: Double) -> String {
      let amount = Double(value) / size
      let tenths = Int((amount * 10).rounded())
      return amount < 10 && tenths < 100 ? decimal(tenths) : "\(Int(amount.rounded()))"
    }
    if value < 1000 { return "\(value)" }
    if value < 999_500 { return tr("\(scaled(1e3))\u{a0}k") }
    if value < 999_500_000 { return tr("\(scaled(1e6))\u{a0}M") }
    return tr("\(scaled(1e9))\u{a0}Md")
  }

  public static func percent(_ value: Double) -> String { tr("\(Int(value.rounded()))\u{a0}%") }

  /// Arrondit vers le bas pour ne jamais annoncer plus que ce qui reste.
  public static func gigabytes(_ bytes: Int) -> String { tr("\(decimal(Int(Double(bytes) / 1_073_741_824 * 10)))\u{a0}Go") }

  public static func date(ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }
  public static func ms(_ date: Date) -> Int { Int(date.timeIntervalSince1970 * 1000) }

  static func calendar(_ zone: TimeZone) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    (calendar.locale, calendar.timeZone) = (Tongue.current.locale, zone)
    return calendar
  }

  static func days(from start: Date, to end: Date, _ calendar: Calendar) -> Int {
    calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
  }

  /// En français le motif est fixé ; ailleurs, les champs voulus sont rangés comme le fait la région.
  static func text(_ date: Date, fr: String, en: String, _ zone: TimeZone) -> String {
    let tongue = Tongue.current
    let format = DateFormatter()
    (format.locale, format.timeZone) = (tongue.locale, zone)
    if tongue == .fr { format.dateFormat = fr } else { format.setLocalizedDateFormatFromTemplate(en) }
    return format.string(from: date)
  }

  /// « 18:40 », ou « 6:40 PM » là où l'horloge compte douze heures.
  static func clock(_ date: Date, _ zone: TimeZone) -> String { text(date, fr: "HH:mm", en: "jmm", zone) }

  /// La même chose pour une heure écrite « 09:00 », telle que l'agent la range.
  static func clock(_ written: String) -> String {
    let parts = written.split(separator: ":").compactMap { Int($0) }
    guard Tongue.current != .fr, parts.count == 2 else { return written }
    return clock(Date(timeIntervalSince1970: Double(parts[0] * 3600 + parts[1] * 60)), .gmt)
  }

  private static func shortDay(_ date: Date, _ zone: TimeZone) -> String { text(date, fr: "d MMM", en: "MMMd", zone) }

  /// « à l’instant », « 12 min », « 3 h », « hier », « 4 déc. ».
  public static func ago(ms: Int, now: Date = .now, zone: TimeZone = .current) -> String {
    let date = date(ms: ms)
    let minutes = Int(now.timeIntervalSince(date) / 60)
    if minutes < 1 { return tr("à l’instant") }
    if minutes < 60 { return tr("\(minutes)\u{a0}min") }
    return switch days(from: date, to: now, calendar(zone)) {
    case 0: tr("\(minutes / 60)\u{a0}h")
    case 1: tr("hier")
    default: shortDay(date, zone)
    }
  }

  /// « à 18:40 », « demain à 09:00 », « jeudi à 09:00 », « 4 janv. à 09:00 ».
  public static func when(ms: Int, now: Date = .now, zone: TimeZone = .current) -> String {
    let date = date(ms: ms)
    let hour = clock(date, zone)
    return switch days(from: now, to: date, calendar(zone)) {
    case 0: tr("à \(hour)")
    case 1: tr("demain à \(hour)")
    case 2...6: tr("\(text(date, fr: "EEEE", en: "EEEE", zone)) à \(hour)")
    case -1: tr("hier à \(hour)")
    default: tr("\(shortDay(date, zone)) à \(hour)")
    }
  }

  /// Le même moment en tête de ligne : « Aujourd’hui à 18:40 », « Hier à 09:12 ».
  public static func moment(ms: Int, now: Date = .now, zone: TimeZone = .current) -> String {
    let date = date(ms: ms)
    if days(from: now, to: date, calendar(zone)) == 0 { return tr("Aujourd’hui à \(clock(date, zone))") }
    return opening(when(ms: ms, now: now, zone: zone))
  }

  /// Avec une majuscule, pour ouvrir une ligne.
  public static func opening(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

  /// Dernier élément d'un chemin.
  public static func name(of path: String) -> String { path.split(separator: "/").last.map(String.init) ?? path }

  /// « 3 fichiers ». La clé de traduction est « %@ fichier|%@ fichiers ».
  public static func plural(_ count: Int, _ one: String, _ many: String) -> String {
    tr(count, one: Phrase(counted: one, count), many: Phrase(counted: many, count))
  }

  /// « 1er », « 2 » ; en anglais « 1st », « 2nd ».
  static func ordinal(_ day: Int) -> String {
    guard Tongue.current == .en else { return day == 1 && Tongue.current == .fr ? "1er" : "\(day)" }
    let end = (11...13).contains(day % 100) ? "th" : [1: "st", 2: "nd", 3: "rd"][day % 10] ?? "th"
    return "\(day)\(end)"
  }

  /// « Claude Code, Principal » : des mots à la suite, sans « et ».
  public static func joined(_ parts: some Sequence<String>) -> String {
    Tongue.current == .ar ? parts.map(\.isolated).joined(separator: "، ") : parts.joined(separator: ", ")
  }

  /// « Camille, Noé et Lina ».
  public static func list(_ names: [String]) -> String {
    guard names.count > 1 else { return names.first ?? "" }
    // En arabe, « et » se colle au dernier mot.
    if Tongue.current == .ar { return "\(joined(names.dropLast())) و\(names[names.count - 1].isolated)" }
    // L'anglais américain met une virgule avant « and » à partir de trois.
    let head = names.dropLast().joined(separator: ", ") + (Tongue.current == .en && names.count > 2 ? "," : "")
    return tr("\(head) et \(names[names.count - 1])")
  }
}
