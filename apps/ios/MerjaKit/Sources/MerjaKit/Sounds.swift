import Foundation

/// Les sons de l'app, avec les règles du Mac (`sound.rs` et `pulse.rs` de `merja-client`). Les fichiers sont ceux de
/// `sounds/`, à la racine du dépôt.
public enum SoundStyle: String, CaseIterable, Sendable {
  case felt, hush, water, velvet, paper

  public var label: String {
    switch self {
    case .felt: tr("Bois feutré")
    case .hush: tr("Murmure")
    case .water: tr("Goutte")
    case .velvet: tr("Velours")
    case .paper: tr("Papier")
    }
  }
}

/// Du moins pressant au plus pressant : quand plusieurs arrivent ensemble, seul le plus pressant s'entend.
public enum SoundMoment: String, CaseIterable, Comparable, Sendable {
  /// Message parti, l'agent s'y met.
  case sent
  case done
  case error
  /// Une question ou une autorisation attend.
  case asks

  /// Dans l'ordre des réglages.
  public static let listed: [SoundMoment] = [.asks, .done, .error, .sent]

  /// La nouvelle d'un réveil envoyé par l'agent.
  public init?(note: String) {
    switch note {
    case "ask": self = .asks
    case "done": self = .done
    case "limit": self = .error
    default: return nil
    }
  }

  public var label: String {
    switch self {
    case .asks: tr("Un agent attend votre réponse")
    case .done: tr("Un agent a terminé")
    case .error: tr("Erreur ou limite atteinte")
    case .sent: tr("Message envoyé")
    }
  }

  private var rank: Int {
    switch self {
    case .sent: 0
    case .done: 1
    case .error: 2
    case .asks: 3
    }
  }

  public static func < (one: SoundMoment, other: SoundMoment) -> Bool { one.rank < other.rank }
}

/// Choix d'un moment qui ne suit pas le style général.
public enum SoundPick: Hashable, Sendable {
  /// « Aucun son ».
  case silent
  case style(SoundStyle)
}

public struct SoundSettings: Equatable, Sendable {
  public var on = true
  /// De 0 à 100.
  public var volume = 60
  public var style = SoundStyle.felt
  /// Absent : le style général.
  public var moments: [SoundMoment: SoundPick] = [:]

  public init() {}

  /// Écrit comme sur le Mac.
  private struct Stored: Codable {
    var on: Bool?
    var volume: Int?
    var style: String?
    var moments: [String: String]?
  }

  private static let silent = "none"

  /// Ce qui manque ou ne se lit pas garde sa valeur par défaut.
  public init(data: Data?) {
    guard let data, let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
    on = stored.on ?? on
    volume = stored.volume ?? volume
    style = stored.style.flatMap(SoundStyle.init(rawValue:)) ?? style
    for (name, pick) in stored.moments ?? [:] {
      guard let moment = SoundMoment(rawValue: name) else { continue }
      moments[moment] = pick == Self.silent ? .silent : SoundStyle(rawValue: pick).map(SoundPick.style)
    }
  }

  public var data: Data {
    let picks = moments.map { moment, pick in
      let name = switch pick {
      case .silent: Self.silent
      case .style(let chosen): chosen.rawValue
      }
      return (moment.rawValue, name)
    }
    let stored = Stored(on: on, volume: volume, style: style.rawValue, moments: Dictionary(uniqueKeysWithValues: picks))
    return (try? JSONEncoder().encode(stored)) ?? Data()
  }

  /// Le style d'un moment. `nil` : « Aucun son ».
  public func style(for moment: SoundMoment) -> SoundStyle? {
    switch moments[moment] {
    case .silent?: nil
    case .style(let chosen)?: chosen
    case nil: style
    }
  }

  /// Le fichier à faire entendre pour ce moment. `nil` : il reste muet.
  public func file(for moment: SoundMoment) -> String? {
    guard on, volume > 0, let chosen = style(for: moment) else { return nil }
    return Self.file(chosen, moment)
  }

  public static func file(_ style: SoundStyle, _ moment: SoundMoment) -> String { "\(style.rawValue)-\(moment.rawValue).wav" }

  /// L'oreille n'entend pas une moitié à mi-course : la courbe suit ce qu'elle perçoit.
  public var gain: Float { Float(pow(Double(min(max(volume, 0), 100)) / 100, 1.5)) }

  /// Ce que l'agent met dans ses notifications. Un moment sans nom est muet.
  public var push: PushSounds { PushSounds(asks: file(for: .asks), done: file(for: .done), error: file(for: .error)) }
}

/// Ce qui mérite un son entre deux lectures des sessions.
public struct SoundWatch: Sendable {
  private struct Before: Sendable {
    var busy: Bool
    var waiting: Bool
    var waitingSince: Int?
    var troubled: Bool

    init(_ session: Session) {
      let works = session.state == .running
        && (session.working == true
          // Entre deux demandes à la suite, rien n'est fini.
          || (session.queued > 0 && session.queueHold == nil)
          // Qui attend reprendra : son travail n'est pas fini.
          || session.waits > 0
          || session.agents.contains { $0.state == .running })
      busy = works || session.waiting
      waiting = session.waiting && session.state == .running
      waitingSince = session.waitingSinceMs
      // Le compte ou l'envoi a été refusé : l'agent s'est arrêté sans avoir fini.
      troubled = session.limited || session.queueHold == .failed
    }

    func moment(_ session: Session) -> SoundMoment? {
      // Celle qui la mène rend compte du travail.
      if session.lead != nil { return nil }
      let now = Before(session)
      let askedAgain = now.waitingSince != nil && waitingSince != nil && now.waitingSince != waitingSince
      let lost = session.toolLeft || session.state != .running
      if now.waiting, !waiting || askedAgain { return .asks }
      if (now.troubled && !troubled) || (busy && lost) { return .error }
      if busy, !now.busy { return now.troubled ? .error : .done }
      return nil
    }
  }

  private var before: [String: Before] = [:]

  public init() {}

  /// Le plus pressant de ce qui a changé. Une première lecture n'apprend rien, une session neuve non plus.
  public mutating func read(_ sessions: [Session]) -> SoundMoment? {
    let known = before
    before = Dictionary(sessions.map { ($0.id, Before($0)) }, uniquingKeysWith: { $1 })
    return sessions.compactMap { known[$0.id]?.moment($0) }.max()
  }
}

/// Après un son, seul un moment plus pressant se fait entendre avant 1,2 s.
public struct SoundGate: Sendable {
  private var last: (moment: SoundMoment, at: ContinuousClock.Instant)?

  public init() {}

  public mutating func lets(_ moment: SoundMoment, at now: ContinuousClock.Instant = .now) -> Bool {
    if let last, now - last.at < .milliseconds(1200), moment <= last.moment { return false }
    last = (moment, now)
    return true
  }
}
