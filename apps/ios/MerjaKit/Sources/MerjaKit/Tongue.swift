import Foundation

/// Langue affichée : celle que le système a retenue pour l'app parmi celles qu'elle propose. iOS permet d'en changer pour Merja seule.
public enum Tongue: String, Sendable, CaseIterable {
  case fr, en

  /// Impose une langue le temps d'un test.
  @TaskLocal public static var forced: Tongue?

  public static var current: Tongue { forced ?? system }

  /// Format des dates et des nombres. En anglais, la région de l'appareil : un Britannique n'écrit pas ses dates comme un Américain.
  public var locale: Locale {
    switch self {
    case .fr: Locale(identifier: "fr_FR")
    case .en: Locale(identifier: "en_\(Locale.current.region?.identifier ?? "US")")
    }
  }

  /// Sous Linux et macOS, où ne tournent que les tests, aucune app ne propose de langue.
  #if os(Linux) || os(macOS)
    private static let system = Tongue.fr
  #else
    private static let system = Bundle.main.preferredLocalizations.lazy.compactMap { Tongue(rawValue: String($0.prefix(2))) }.first ?? .en
  #endif

  /// Forme à employer pour ce nombre, selon les règles de la langue (CLDR).
  func form(_ count: Int) -> String {
    switch self {
    case .fr: abs(count) < 2 ? "one" : "other"
    case .en: abs(count) == 1 ? "one" : "other"
    }
  }

  // MARK: Tables

  struct Table: Decodable, Sendable {
    var phrases: [String: String] = [:]
    /// Par forme : « one », « other »…
    var plurals: [String: [String: String]] = [:]
  }

  private static let shown = load(system)
  /// Les autres langues ne servent qu'aux tests : lues à la première demande.
  private static let others = Dictionary(uniqueKeysWithValues: allCases.map { ($0, load($0)) })

  var table: Table { self == Self.system ? Self.shown : Self.others[self] ?? Table() }

  /// Une table par partie de l'app. Le français n'en a pas : il est dans le code.
  private static func load(_ tongue: Tongue) -> Table {
    guard tongue != .fr else { return Table() }
    return ["kit", "views", "app"].reduce(into: Table()) { all, part in
      guard let url = Bundle.module.url(forResource: "\(tongue.rawValue).\(part)", withExtension: "json"),
        let data = try? Data(contentsOf: url), let table = try? JSONDecoder().decode(Table.self, from: data)
      else { return }
      all.phrases.merge(table.phrases) { first, _ in first }
      all.plurals.merge(table.plurals) { first, _ in first }
    }
  }
}

/// Une phrase écrite en français dans le code. Ses valeurs deviennent « %@ » dans la clé qui sert à la traduire.
/// Seule une phrase littérale convient : un texte calculé ne se traduit pas, et ne compile pas ici.
public struct Phrase: ExpressibleByStringInterpolation, Sendable {
  let template: String
  let values: [String]

  public init(stringLiteral value: String) { (template, values) = (value, []) }
  public init(stringInterpolation parts: StringInterpolation) { (template, values) = (parts.template, parts.values) }

  /// Un nom précédé de son nombre.
  init(counted name: String, _ count: Int) { (template, values) = ("%@\u{a0}\(name)", [String(count)]) }

  public struct StringInterpolation: StringInterpolationProtocol {
    var template = ""
    var values: [String] = []

    public init(literalCapacity: Int, interpolationCount: Int) {}
    public mutating func appendLiteral(_ literal: String) { template += literal }
    public mutating func appendInterpolation(_ value: some CustomStringConvertible) {
      template += "%@"
      values.append(value.description)
    }
  }

  /// Une espace insécable ne change pas la phrase : les tables n'en ont pas.
  var key: String { template.replacingOccurrences(of: "\u{a0}", with: " ") }

  /// Remplace « %@ » dans l'ordre, ou « %2$@ » par sa place, quand la langue range les mots autrement.
  static func fill(_ template: String, _ values: [String]) -> String {
    var (text, next, rest) = ("", 0, Substring(template))
    while let sign = rest.firstIndex(of: "%") {
      text += rest[..<sign]
      let after = rest[rest.index(after: sign)...]
      let digits = after.prefix(while: \.isNumber)
      if after.hasPrefix("@") {
        text += next < values.count ? values[next] : ""
        next += 1
        rest = after.dropFirst()
      } else if let place = Int(digits), after.dropFirst(digits.count).hasPrefix("$@") {
        text += values.indices.contains(place - 1) ? values[place - 1] : ""
        rest = after.dropFirst(digits.count + 2)
      } else {
        text += "%"
        rest = after
      }
    }
    return text + rest
  }
}

/// La phrase dans la langue affichée. Sans traduction, elle reste en français : `scripts/phrases.mjs` refuse ce cas.
/// `sense` sépare deux emplois d'un même mot français qu'une autre langue distingue : « Terminer » une session, ou une étape.
public func tr(_ phrase: Phrase, sense: StaticString? = nil) -> String {
  let key = sense.map { "\(phrase.key) [\($0)]" } ?? phrase.key
  return Phrase.fill(Tongue.current.table.phrases[key] ?? phrase.template, phrase.values)
}

/// Une phrase accordée avec un nombre. `many` porte toutes les valeurs ; une autre langue peut avoir plus de deux formes.
public func tr(_ count: Int, one: Phrase, many: Phrase) -> String {
  let tongue = Tongue.current
  let form = tongue.form(count)
  if let forms = tongue.table.plurals["\(one.key)|\(many.key)"], let template = forms[form] ?? forms["other"] {
    return Phrase.fill(template, many.values)
  }
  let phrase = count.magnitude < 2 ? one : many
  return Phrase.fill(phrase.template, phrase.values)
}
