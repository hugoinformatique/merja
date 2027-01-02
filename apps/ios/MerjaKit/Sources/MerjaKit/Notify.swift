import Foundation

/// Quand cet iPhone veut être prévenu. Rangé par `Shared`, lu par l'app et ses extensions.
public enum NotifyMode: String, CaseIterable, Sendable {
  case always, running, never

  public var label: String {
    switch self {
    case .always: tr("Toujours")
    case .running: tr("App ouverte")
    case .never: tr("Jamais")
    }
  }

  public var explanation: String {
    switch self {
    case .always: tr("Vous êtes prévenu même quand l’app est fermée.")
    case .running: tr("Vous êtes prévenu tant que l’app est ouverte, à l’écran ou en arrière-plan. iOS peut retarder.")
    case .never: tr("Ni notification ni activité en direct.")
    }
  }

  public var symbol: String {
    switch self {
    case .always: "bell.badge"
    case .running: "bell"
    case .never: "bell.slash"
    }
  }

  /// Celui que donne le bouton du centre de contrôle.
  public var next: NotifyMode {
    switch self {
    case .always: .running
    case .running: .never
    case .never: .always
    }
  }

  /// Ce que ce mode demande à un serveur, selon qu'il connaît `push.when`. Sans elle, un serveur inscrit
  /// préviendrait toujours : « App ouverte » s'y désinscrit.
  public func inscription(supportsWhen: Bool) -> PushInscription {
    switch self {
    case .always: .register(supportsWhen ? .always : nil)
    case .running: supportsWhen ? .register(.running) : .unregister
    case .never: .unregister
    }
  }
}

public enum PushInscription: Equatable, Sendable {
  case register(PushWhen?)
  case unregister
}

/// Une activité en direct à l'écran, vue par ce qui décide laquelle garder.
public struct ShownActivity: Equatable, Sendable {
  public var id: String
  public var link: String
  /// Date de l'état affiché, en secondes.
  public var at: Int

  public init(id: String, link: String, at: Int) { (self.id, self.link, self.at) = (id, link, at) }

  /// Celles à terminer : une seule reste par serveur relié, la plus récente.
  public static func surplus(_ shown: [ShownActivity], servers: Set<String>) -> Set<String> {
    let kept = Dictionary(grouping: shown.filter { servers.contains($0.link) }, by: \.link)
      .compactMap { $0.value.max { ($0.at, $0.id) < ($1.at, $1.id) }?.id }
    return Set(shown.map(\.id)).subtracting(kept)
  }
}

public enum AlertKind: String, CaseIterable, Sendable {
  case approval, plan, folder, question, done, open

  /// `guarded` : Face ID est exigé pour autoriser, aucun bouton n'autorise hors de l'app.
  public init(_ ask: LiveAsk, guarded: Bool) {
    // Sans réponse à choisir, la demande se règle au terminal : aucun bouton.
    if ask.content.isPartial || ask.content.hasNothingToPick || (ask.content.isApproval && guarded) {
      self = .open
      return
    }
    self = switch ask.content {
    case .approval: .approval
    case .plan: .plan
    case .folder: .folder
    case .question: .question
    case .unknown: .open
    }
  }
}

/// Le texte d'une notification, le même qu'elle arrive d'Apple ou que l'app l'écrive à son réveil.
public struct NoticeText: Equatable, Sendable {
  public var title = ""
  public var subtitle = ""
  public var body = ""
  public var kind = AlertKind.open
  /// Une question : elle passe malgré un mode de concentration.
  public var urgent = false
  public var session: String?
  public var name: String?
  public var request: String?
  public var ask: LiveAsk?

  public init?(note: String, about: String?, live: Live, guarded: Bool) {
    switch note {
    case "ask":
      guard let ask = live.ask, let line = live.leading else { return nil }
      title = line.name
      subtitle = ask.content.title
      body = ask.content.subject
        ?? (ask.others > 0
          ? tr(ask.others, one: "Et \(ask.others)\u{a0}autre demande", many: "Et \(ask.others)\u{a0}autres demandes")
          : tr("Ouvrez Merja pour répondre"))
      if case .question(let question) = ask.content, !question.options.isEmpty { body = question.options.joined(separator: "\n") }
      kind = AlertKind(ask, guarded: guarded)
      urgent = true
      (session, request, self.ask) = (ask.session, ask.request, ask)
    case "done", "limit":
      guard let about else { return nil }
      let told = live.told(about)
      let line = told?.line
      title = about
      if note == "limit" { body = tr("La limite du compte est atteinte. Changez de compte pour continuer.") } else {
        body = line?.workedMs.map { tr("Terminé en \(Format.lasting(ms: $0))") } ?? tr("Terminé")
      }
      // « Continuer » écrit sans ouvrir l'app : jamais dans le doute sur la session.
      if let line { (session, name) = (line.session, about) }
      kind = note == "done" && told?.sure == true ? .done : .open
    default: return nil
    }
  }
}

/// Un envoi silencieux de l'agent : l'app, réveillée, écrit elle-même la notification.
public struct Wake: Equatable, Sendable {
  public var link: String
  public var note: String
  /// `Live` chiffré.
  public var sealed: String
  /// Nom chiffré de la session, pour une fin ou une limite.
  public var about: String?
  public var silent: Bool

  /// `nil` : ce n'est pas un réveil, ou iOS affiche déjà cet envoi.
  public init?(_ info: [AnyHashable: Any]) {
    guard (info["aps"] as? [AnyHashable: Any])?["alert"] == nil, let link = info["link"] as? String,
      let note = info["note"] as? String, let sealed = info["sealed"] as? String
    else { return nil }
    (self.link, self.note, self.sealed) = (link, note, sealed)
    about = info["about"] as? String
    silent = info["silent"] as? Bool ?? false
  }

  public struct Writing: Equatable, Sendable {
    /// La même nouvelle remplace la précédente au lieu de s'y ajouter.
    public var id: String
    public var text: NoticeText
    public var sound: Bool
  }

  /// La notification à écrire. `watching` : le serveur que l'app montre à l'écran, qui dit déjà tout.
  public func writing(_ live: Live, about name: String?, mode: NotifyMode, watching: String?, guarded: Bool) -> Writing? {
    guard mode == .running, watching != link, let text = NoticeText(note: note, about: name, live: live, guarded: guarded) else { return nil }
    return Writing(id: "wake.\(link).\(text.request ?? "\(note).\(text.title)")", text: text, sound: !silent)
  }
}
