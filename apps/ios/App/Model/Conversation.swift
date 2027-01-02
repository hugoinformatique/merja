import MerjaKit
import SwiftUI

/// Une conversation suivie en direct.
@Observable final class Conversation {
  struct Outgoing: Identifiable, Hashable {
    let id = UUID()
    var text: String
    var images = 0
    /// Noms des fichiers joints.
    var files: [String] = []
    /// Dernier message de l'utilisateur connu au moment de l'envoi.
    var after: Int
  }

  let session: String
  private(set) var chat: Chat?
  private(set) var passages: [Passage] = []
  private(set) var failure: Failure?
  /// Envoyés, pas encore repris par l'outil.
  private(set) var outgoing: [Outgoing] = []
  private(set) var commands: [ChatCommand]?
  /// Demandes à la suite. Absentes si l'agent est trop ancien pour les garder.
  private(set) var queue: Queue?
  /// Ce que la session attend avant de reprendre seule.
  private(set) var waits: [Wait] = []
  /// La reprise en cours d'écriture ou à relire, et la carte de changement de sujet.
  private(set) var recap: Recap?
  private(set) var topic: SessionTopic?
  /// Les contrôles passés depuis la dernière modification du code.
  private(set) var proofs: [Proof] = []
  /// La mesure d'une conversation longue au moment où une commande est partie.
  var settled: Int?
  /// États gardés avant chaque demande, pour proposer le retour sur la demande elle-même.
  private(set) var points: [RestorePoint] = []
  /// Images jointes au prochain message.
  private(set) var pictures: [Picture] = []
  /// Fichiers joints au prochain message.
  private(set) var files: [Joined] = []
  var draft: String { didSet { Vault.shared.set(draft.isEmpty ? nil : draft, forKey: "draft.\(session)") } }

  /// Affichée, ou en attente d'une réponse : elle se relit à chaque changement.
  var isWatched: Bool { watchers > 0 || chat?.requests.isEmpty == false }
  @ObservationIgnored private var watchers = 0
  @ObservationIgnored private var isReading = false
  @ObservationIgnored private var again = false
  /// Images des demandes à la suite, pour les retrouver si on les modifie.
  @ObservationIgnored private var kept: [String: Picture] = [:]
  /// Et les noms de leurs fichiers.
  @ObservationIgnored private var keptFiles: [String: Joined] = [:]
  @ObservationIgnored private let api: MerjaAPI
  @ObservationIgnored private let changed: () -> Void

  init(_ session: String, api: MerjaAPI, changed: @escaping () -> Void) {
    (self.session, self.api, self.changed) = (session, api, changed)
    draft = Vault.shared.string(forKey: "draft.\(session)") ?? ""
  }

  func watch() async {
    watchers += 1
    await read()
  }
  func leave() { watchers = max(0, watchers - 1) }

  /// Les événements arrivent plus vite que les réponses : une lecture va à son terme, une seule autre
  /// rattrape le reste.
  func read() async {
    guard !isReading else {
      again = true
      return
    }
    isReading = true
    defer { isReading = false }
    repeat {
      again = false
      do {
        let known = chat
        let next = try await api.chat(session, after: known)
        adopt(known.map { $0.merged(with: next) } ?? next)
        failure = nil
      } catch is CancellationError {
        return
      } catch {
        failure = error as? Failure ?? .offline
        return
      }
    } while again
    if queue?.items.isEmpty == false { await readQueue() }
    if !waits.isEmpty { await readWaits(capable: true, count: waits.count) }
    if recap != nil { await readRecap(capable: true, flagged: true) }
    if topic != nil { await readTopic(capable: true, flagged: true) }
  }

  func readWaits(capable: Bool, count: Int) async { waits = await api.waiting(session, capable: capable, count: count, known: waits) }

  func stopWaiting(_ wait: Wait) async throws { waits = try await api.stopWaiting(session, wait.id).items }

  // MARK: Preuve de fin

  func readProofs(capable: Bool) async {
    let asked = chat?.revision
    let found = await api.proven(session, capable: capable && chat?.busy == false)
    // La conversation a bougé pendant la lecture : la suivante dira vrai.
    if !Task.isCancelled, chat?.revision == asked { proofs = found }
  }

  func runChecks() async throws {
    if let queued = try await api.checking(session) { queue = queued } else { await readProofs(capable: true) }
  }

  // MARK: Continuer ailleurs

  func readRecap(capable: Bool, flagged: Bool) async { recap = await api.carried(session, capable: capable, flagged: flagged, known: recap) }
  func readTopic(capable: Bool, flagged: Bool) async { topic = await api.proposed(session, capable: capable, flagged: flagged, known: topic) }

  func askRecap(_ source: RecapSource?) async throws { recap = try await api.askRecap(session, source: source) }

  func forgetRecap() async throws {
    try await api.forgetRecap(session)
    carried()
  }

  /// La reprise a servi, ou n'est plus voulue.
  func carried() { (recap, savedRecap) = (nil, nil) }

  /// Le texte modifié survit à l'écran fermé et à un envoi manqué.
  var savedRecap: String? {
    get { Vault.shared.string(forKey: "recap.\(session)") }
    set { Vault.shared.set(newValue, forKey: "recap.\(session)") }
  }

  /// `/clear` ou `/compact`, sans emporter les images ni les fichiers du champ.
  func command(_ command: LongTalk.Command) async throws { try await api.say(session, command.rawValue) }

  func decide(_ action: TopicAction) async throws -> TopicOutcome {
    let done = try await api.decide(session, action)
    topic = nil
    return done
  }

  /// Un agent plus ancien n'en garde pas : la liste reste vide.
  func readPoints() async { if let found = try? await api.points(session) { points = found.items } }

  func readQueue() async {
    do { queue = try await api.queue(session) } catch let error as Failure where error.code == "route_not_found" || error.code == "not_found" { queue = nil } catch {}
  }

  private func adopt(_ next: Chat) {
    let seen = next.lastUserOrder
    let seenBefore = chat?.lastUserOrder
    let hadRequests = chat?.requests
    if chat?.items != next.items { passages = Passage.group(next.items) }
    chat = next
    // Un tour commence, ou a eu lieu sans être vu : l'ancienne preuve ne vaut plus.
    if next.busy || next.lastUserOrder != seenBefore { proofs = [] }
    outgoing.removeAll { seen > $0.after }
    if hadRequests != next.requests { changed() }
  }

  func earlier() async throws {
    guard let known = chat, known.hasEarlier, let first = known.items.first?.order else { return }
    let past = try await api.chat(session, before: first)
    if let now = chat { adopt(now.preceded(by: past)) }
  }

  func send(_ text: String) async throws {
    let (joined, documents) = (pictures, files)
    (pictures, files) = ([], [])
    try await deliver(text, joined, documents)
  }

  /// Un envoi manqué rend ses images et ses fichiers au champ.
  private func deliver(_ text: String, _ joined: [Picture], _ documents: [Joined]) async throws {
    let message = Outgoing(text: text, images: joined.count, files: documents.map(\.name), after: chat?.lastUserOrder ?? -1)
    outgoing.append(message)
    do { try await Chime.shared.send { try await api.say(session, text, images: joined.compactMap(\.saved), files: documents.compactMap(\.saved)) } } catch {
      outgoing.removeAll { $0.id == message.id }
      pictures = joined + pictures
      files = documents + files
      throw error
    }
  }

  // MARK: À la suite

  /// L'agent l'enverra quand l'outil aura fini, iPhone éteint ou non.
  func enqueue(_ text: String, resume: Bool = false) async throws {
    let joined = resume ? [] : pictures
    let documents = resume ? [] : files
    if !resume { (pictures, files) = ([], []) }
    for picture in joined { if let id = picture.saved { kept[id] = picture } }
    for file in documents { if let id = file.saved { keptFiles[id] = file } }
    let next = AddToQueue(files: documents.compactMap(\.saved), images: joined.compactMap(\.saved), resume: resume, text: text)
    do { queue = try await Chime.shared.send { try await api.enqueue(session, next) } } catch {
      pictures = joined + pictures
      files = documents + files
      throw error
    }
  }

  func pause(_ paused: Bool) async throws { queue = try await api.pauseQueue(session, paused) }
  func unqueue(_ item: QueuedMessage) async throws {
    queue = try await api.unqueue(session, item.id)
    if item.recap { carried() }
  }

  /// Revient dans le champ. Retirée d'abord : partie entre-temps, elle ne doit pas revenir.
  func edit(_ item: QueuedMessage) async throws {
    try await unqueue(item)
    draft = [item.text, draft].filter { !$0.isEmpty }.joined(separator: "\n\n")
    pictures = pictures(of: item) + pictures
    files = files(of: item) + files
  }

  func sendNow(_ item: QueuedMessage) async throws {
    try await unqueue(item)
    do { try await deliver(item.text, pictures(of: item), files(of: item)) } catch {
      if draft.isEmpty { draft = item.text }
      throw error
    }
  }

  private func pictures(of item: QueuedMessage) -> [Picture] {
    item.images.map { id in
      // Jointe depuis un autre appareil, elle n'a pas de vignette ici.
      kept[id] ?? Picture(thumb: UIImage(systemName: "photo") ?? UIImage(), saved: id)
    }
  }

  private func files(of item: QueuedMessage) -> [Joined] {
    // Joint depuis un autre appareil, son nom n'est pas connu ici.
    item.files.map { keptFiles[$0] ?? Joined(name: tr("Fichier"), saved: $0) }
  }

  /// Les noms s'affichent tout de suite, les envois suivent un à un : un seul fichier en mémoire à la fois.
  func join(_ urls: [URL]) async {
    var waiting: [(Joined.ID, URL)] = []
    for url in urls {
      let fits: Void? = await AppModel.shared.attempt {
        try Attached.check(size: PickedFile.size(of: url), already: files.count)
      }
      guard fits != nil else { continue }
      let file = Joined(name: url.lastPathComponent)
      files.append(file)
      waiting.append((file.id, url))
    }
    for (id, url) in waiting {
      guard let name = files.first(where: { $0.id == id })?.name else { continue }
      let saved = await AppModel.shared.attempt {
        let data = try await PickedFile.data(at: url)
        return try await api.add(file: data, named: name, to: session)
      }
      guard let index = files.firstIndex(where: { $0.id == id }) else { continue }
      if let saved { (files[index].saved, files[index].text) = (saved.id, saved.text) } else { files.remove(at: index) }
    }
  }

  func drop(_ id: Joined.ID) { files.removeAll { $0.id == id } }

  /// La vignette s'affiche tout de suite, l'envoi suit : écrire le message laisse le temps à l'image d'arriver.
  func attach(_ data: Data) async throws {
    let ready = try await PictureFile.prepare(data)
    guard pictures.count < Picture.most else { throw Failure("too_many_images") }
    let picture = Picture(thumb: ready.thumb)
    pictures.append(picture)
    Task {
      let saved = await AppModel.shared.attempt { try await api.add(image: ready.data, to: session) }
      guard let index = pictures.firstIndex(where: { $0.id == picture.id }) else { return }
      if let saved { pictures[index].saved = saved.id } else { pictures.remove(at: index) }
    }
  }

  /// Une capture annotée part tout de suite, sans emporter le brouillon ni les images en cours. Faux quand
  /// une question attend sa réponse : la capture et son texte rejoignent alors le champ.
  func show(_ image: Data, saying text: String) async throws -> Bool {
    let ready = try await PictureFile.prepare(image)
    let saved = try await api.add(image: ready.data, to: session)
    // Depuis la page du projet, la conversation n'a pas encore été lue : la bulle en attente s'y repère.
    if chat == nil { await read() }
    let message = Outgoing(text: text, images: 1, after: chat?.lastUserOrder ?? -1)
    outgoing.append(message)
    do {
      try await Chime.shared.send { try await api.say(session, text, images: [saved.id]) }
      return true
    } catch {
      outgoing.removeAll { $0.id == message.id }
      guard (error as? Failure)?.code == "request_pending", pictures.count < Picture.most else { throw error }
      pictures.append(Picture(thumb: ready.thumb, saved: saved.id))
      draft = [draft, text].filter { !$0.isEmpty }.joined(separator: "\n\n")
      return false
    }
  }

  func detach(_ id: Picture.ID) { pictures.removeAll { $0.id == id } }

  /// Première demande d'une session neuve : l'outil met quelques secondes à démarrer.
  func open(with text: String) {
    let message = Outgoing(text: text, after: -1)
    outgoing.append(message)
    Task {
      for _ in 0..<40 {
        await read()
        if chat?.state == .ready {
          do {
            try await api.say(session, text)
            return Chime.shared.ring(.sent)
          } catch let error as Failure where error.code != "session_starting" && error.code != "chat_not_ready" { break } catch {}
        } else if let state = chat?.state, state != .starting { break }
        try? await Task.sleep(for: .milliseconds(700))
      }
      // Rien n'est perdu : le message revient dans le champ.
      outgoing.removeAll { $0.id == message.id }
      if draft.isEmpty { draft = text }
      Chime.shared.ring(.error)
      await AppModel.shared.attempt { throw Failure("session_starting") }
    }
  }

  func interrupt() async throws { try await api.interrupt(session) }

  func reply(_ request: String, _ reply: ChatReply) async throws {
    do { try await api.reply(session, request: request, reply) } catch let failure as Failure where failure.code == "request_closed" {
      settle(request)
      throw failure
    }
    settle(request)
    Task { await read() }
  }

  /// La demande part tout de suite ; la lecture suivante confirme.
  private func settle(_ request: String) {
    guard var now = chat else { return }
    now.requests.removeAll { $0.id == request }
    adopt(now)
  }

  func loadCommands() async {
    if commands == nil { commands = try? await api.commands(session) }
  }
}
