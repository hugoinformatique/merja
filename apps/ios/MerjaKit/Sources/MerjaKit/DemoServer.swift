#if !os(watchOS)
import Foundation

/// Un serveur imaginaire, dans l'app : pour l'essayer sans rien installer, et pour les captures. Il part
/// de vraies réponses de l'agent (apps/ios/Demo) et réagit aux gestes. Aucune requête ne sort de l'iPhone.
public actor DemoServer: Wire {
  private let folder: URL
  /// Durée d'une étape. Zéro pour les tests.
  let pace: Duration
  private let shift: Int
  var sessions: [Session] = []
  var chats: [String: Chat] = [:]
  private var step: [String: LiveStep] = [:]
  var since: [String: Int] = [:]
  private var queues: [String: Queue] = [:]
  var waits: [String: [Wait]] = [:]
  var recaps: [String: Recap] = [:]
  var topics: [String: SessionTopic] = [:]
  private var typed: [String: String] = [:]
  private var merged: Set<Int> = []
  /// Copies de travail ouvertes pendant la visite, et celles qui ont été retirées.
  private var copies: [Worktree] = []
  private var removed: Set<String> = []
  /// Noms et notes donnés pendant la visite, par dossier.
  private var labels: [String: WorktreeLabel] = [:]
  /// Ce qui a été enregistré pendant la visite, et le dernier commit.
  private var saved: Set<String> = []
  private var commit: GitCommit?
  private var push = PushStatus(activity: false, registered: false)
  private var voice = VoiceStatus()
  /// Comptes après les gestes de la visite, et noms des fichiers déposés.
  private var declared: Accounts?
  private var dropped: [String: String] = [:]
  /// Sessions dont les contrôles manquants ont été demandés.
  private var checked: Set<String> = []
  private var weights: [String: DemoWeight] = [:]
  private var listeners: [Int: AsyncStream<WireMessage>.Continuation] = [:]
  /// Ce que la visite a changé aux tâches, aux demandes, aux états gardés et aux tickets.
  var routines: [Routine]?
  var prompts: [SavedPrompt]?
  var points: [String: [RestorePoint]] = [:]
  var taken: [Int: String] = [:]
  var count = 0
  var agent = DemoAgent()
  var desk = DemoDesk()
  private var started = false

  public init(folder: URL, pace: Duration = .milliseconds(900), now: Date = .now) {
    self.folder = folder
    self.pace = pace
    struct Recorded: Decodable { var at_ms: Int }
    let recorded = (try? Data(contentsOf: folder.appending(path: "recorded.json")))
      .flatMap { try? JSONDecoder().decode(Recorded.self, from: $0) }
    shift = Format.ms(now) - (recorded?.at_ms ?? Format.ms(now))
  }

  // MARK: Réponses enregistrées

  /// Une réponse, ramenée au présent, dans la langue affichée.
  func recorded(_ name: String) throws -> Data {
    guard let text = try? String(contentsOf: folder.appending(path: "\(name).json"), encoding: .utf8) else {
      throw Failure("not_found")
    }
    let moved = text.replacing(/_ms": (\d{13})/) { "_ms\": \((Int($0.1) ?? 0) + shift)" }
    let days = shift / 86_400_000
    guard days != 0 else { return try translated(Data(moved.utf8)) }
    let format = DateFormatter()
    (format.locale, format.timeZone, format.dateFormat) = (Locale(identifier: "en_US_POSIX"), .gmt, "yyyy-MM-dd")
    let dated = moved.replacing(/"date": "(\d{4}-\d{2}-\d{2})"/) { match in
      let day = format.date(from: String(match.1))?.addingTimeInterval(Double(days) * 86_400)
      return "\"date\": \"\(day.map(format.string) ?? String(match.1))\""
    }
    return try translated(Data(dated.utf8))
  }

  /// L'enregistrement est en français. Ailleurs, chaque chaîne trouvée en entier dans la table de la langue
  /// (à défaut, celle de l'anglais) est remplacée, jamais les clés.
  private func translated(_ data: Data) throws -> Data {
    let tongue = Tongue.current
    guard tongue != .fr else { return data }
    let table = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: localized("", ".table.json", tongue)))
    func said(_ value: Any) -> Any {
      switch value {
      case let text as String: table[text] ?? text
      case let list as [Any]: list.map(said)
      case let object as [String: Any]: object.mapValues(said)
      default: value
      }
    }
    return try JSONSerialization.data(withJSONObject: said(JSONSerialization.jsonObject(with: data)))
  }

  /// Le fichier de la langue affichée, « site.en.html » ou « en.table.json », à défaut celui de l'anglais.
  private func localized(_ name: String, _ suffix: String, _ tongue: Tongue) -> URL {
    let file = { (code: String) in self.folder.appending(path: name.isEmpty ? "\(code)\(suffix)" : "\(name).\(code)\(suffix)") }
    let own = file(tongue.rawValue)
    return FileManager.default.fileExists(atPath: own.path(percentEncoded: false)) ? own : file("en")
  }

  func load<T: Decodable>(_ name: String, _ type: T.Type = T.self) throws -> T {
    try MerjaAPI.decode(from: recorded(name))
  }

  var now: Int { Format.ms(.now) }

  private func start() throws {
    guard !started else { return }
    started = true
    sessions = try load("sessions")
    for index in sessions.indices where sessions[index].kind == .claude { sessions[index].effort = "medium" }
    for session in sessions where session.kind.talks {
      chats[session.id] = try load("chat-\(session.id)", Chat.self)
      since[session.id] = session.lastActivityMs ?? now
    }
    step["demo-1"] = LiveStep(action: .edit, text: "src/components/Reservation.astro")
    awaitChecks(12)
    addWorker()
    addVisitor()
    var stopped = sessions[0]
    (stopped.id, stopped.name, stopped.state) = ("demo-7", tr("Photos allégées"), .interrupted)
    (stopped.working, stopped.waiting, stopped.agents) = (nil, false, [])
    stopped.lastActivityMs = now - 26 * 3_600_000
    sessions.append(stopped)
    chats["demo-7"] = Chat(agents: [], busy: false, epoch: "demo", full: true, hasEarlier: false, items: [
      item(1, .user(.init(images: 0, text: tr("Allège les photos de l’atelier sans perte visible")))),
      item(2, .assistant(.init(streaming: false, text: tr("Douze photos sur vingt sont converties. Il reste la galerie.")))),
    ], removed: [], requests: [], revision: 1, state: .interrupted)
  }

  /// Une session qui avance toute seule, étape après étape.
  private func addWorker() {
    let id = "demo-6"
    var session = sessions[0]
    (session.id, session.name, session.cwd) = (id, tr("Page d’accueil"), "/home/demo/projets/atelier-velo")
    (session.working, session.waiting, session.agents) = (true, false, [])
    (session.createdAtMs, session.lastActivityMs) = (now - 7 * 60_000, now)
    sessions.insert(session, at: 0)
    since[id] = now - 4 * 60_000 - 12_000
    let tasks = [tr("Lire la page actuelle"), tr("Écrire l’en-tête"), tr("Ajouter les horaires"), tr("Relier le formulaire"), tr("Lancer les tests")]
    chats[id] = Chat(agents: [], busy: true, epoch: "demo", full: true, hasEarlier: false, items: [
      item(1, .user(.init(images: 0, text: tr("Refais la page d’accueil : les horaires en haut, puis la réservation."))), ago: 252_000),
      item(2, .assistant(.init(streaming: false, text: tr("Je pars de la page actuelle et je garde ses textes."))), ago: 246_000),
      item(3, .tool(tool(.tasks, "TodoWrite", nil, tasks: states(tasks, done: 1))), ago: 240_000),
      item(4, .tool(tool(.read, "Read", "src/pages/index.astro", .done, ms: 300)), ago: 236_000),
      item(5, .tool(tool(.edit, "Edit", "src/components/Entete.astro", .running)), ago: 60_000),
    ], removed: [], requests: [], revision: 1, state: .ready)
    step[id] = LiveStep(action: .edit, text: "src/components/Entete.astro")
    let steps: [(ToolAction, String, String, Int)] = [
      (.edit, "Edit", "src/components/Horaires.astro", 2), (.read, "Read", "src/horaires.ts", 2),
      (.edit, "Edit", "src/components/Reservation.astro", 3), (.command, "Bash", "npm run build", 4),
      (.command, "Bash", "npm test", 4),
    ]
    guard pace > .zero else { return }
    _ = Task {
      for (index, (action, name, subject, done)) in steps.enumerated() {
        try await Task.sleep(for: pace * 9)
        self.change(id) { chat in
          Self.settle(&chat)
          chat.items.append(self.item(6 + index, .tool(self.tool(action, name, subject, .running))))
          if case .tool(var list) = chat.items[2].content {
            list.tasks = self.states(tasks, done: done)
            chat.items[2].content = .tool(list)
          }
        }
        step[id] = LiveStep(action: action, text: subject)
      }
      try await Task.sleep(for: pace * 9)
      self.finish(id, tr("La page d’accueil est prête. Les horaires ouvrent la page, la réservation suit.\n\n- **5 tests** passent\n- aucun texte n’a été perdu"))
    }
  }

  /// Claude Code lancé à la main dans un terminal : Merja le reconnaît et lit sa conversation. Ce qu'on
  /// lui envoie finit par une demande qui ne se règle que dans le terminal.
  private func addVisitor() {
    var session = sessions[0]
    (session.id, session.name, session.cwd) = (Self.visitor, tr("Essai à la main"), "/home/demo/projets/facturation")
    (session.kind, session.accountId, session.title, session.projectPath, session.conversationId) = (.shell, nil, nil, nil, nil)
    (session.working, session.waiting, session.agents) = (false, false, [])
    (session.effort, session.model) = (nil, nil)
    session.agent = LiveAgent(accountId: "claude-atelier", chat: .available, name: "Claude Code", tool: "claude")
    (session.createdAtMs, session.lastActivityMs) = (now - 30 * 3_600_000, now - 28 * 3_600_000)
    sessions.append(session)
    since[session.id] = now - 28 * 3_600_000
    chats[session.id] = Chat(agents: [], busy: false, epoch: "demo", full: true, hasEarlier: false, items: [
      item(1, .user(.init(images: 0, text: tr("Résume le journal du serveur")))),
      item(2, .assistant(.init(streaming: false, text: tr("Rien d’anormal depuis ce matin.")))),
    ], removed: [], requests: [], revision: 1, state: .ready)
  }

  private static let visitor = "demo-8"

  private func askInTerminal(_ id: String) {
    count += 1
    let call = tool(.other, "Claude Code", nil, .running)
    let request = ChatRequest(atMs: now, content: .approval(.init(choices: [], tool: call)), id: "demo-terminal-\(count)", terminal: true)
    change(id) { chat in
      chat.busy = false
      chat.requests = [request]
    }
  }

  // MARK: Fabrique

  func item(_ order: Int, _ content: ChatContent, ago: Int = 0) -> ChatItem {
    ChatItem(atMs: now - ago, content: content, id: "demo-item-\(order)-\(count)", order: order)
  }

  private func tool(_ action: ToolAction, _ name: String, _ subject: String?, _ state: ToolState = .done, ms: Int? = nil, tasks: [ChatTask] = []) -> ChatTool {
    ChatTool(action: action, answers: [], durationMs: ms, files: [], name: name, outputTruncated: false, state: state, subject: subject, tasks: tasks)
  }

  private func states(_ tasks: [String], done: Int) -> [ChatTask] {
    tasks.enumerated().map { ChatTask(label: $1, state: $0 < done ? .done : $0 == done ? .active : .pending) }
  }

  private static func settle(_ chat: inout Chat, _ state: ToolState = .done) {
    for index in chat.items.indices {
      if case .tool(var tool) = chat.items[index].content, tool.state == .running {
        tool.state = state
        tool.durationMs = tool.durationMs ?? 900
        chat.items[index].content = .tool(tool)
      }
    }
  }

  func change(_ id: String, _ body: (inout Chat) -> Void) {
    guard var chat = chats[id] else { return }
    body(&chat)
    chat.revision += 1
    chats[id] = chat
    if let index = sessions.firstIndex(where: { $0.id == id }) {
      sessions[index].waiting = !chat.requests.isEmpty
      sessions[index].working = chat.busy
      sessions[index].lastActivityMs = now
    }
    announce(.chat, id)
    announce(.sessions, id)
  }

  func announce(_ topic: Topic, _ id: String? = nil) {
    let event = ServerEvent.changed(.init(id: id, topic: topic))
    if let data = try? MerjaAPI.encoder.encode(event) { broadcast(data) }
  }

  func broadcast(_ event: Data) {
    for listener in listeners.values { listener.yield(.text(String(decoding: event, as: UTF8.self))) }
  }

  private func finish(_ id: String, _ text: String) {
    change(id) { chat in
      Self.settle(&chat)
      chat.items.append(self.item((chat.items.last?.order ?? 0) + 1, .assistant(.init(streaming: false, text: text))))
      chat.busy = false
    }
    (step[id], since[id]) = (nil, now)
    next(id)
  }

  /// Écrit la réponse par morceaux, comme un vrai modèle.
  private func speak(_ id: String, _ text: String) async throws {
    let order = (chats[id]?.items.last?.order ?? 0) + 1
    let words = text.split(separator: " ", omittingEmptySubsequences: false)
    count += 1
    let spoken = item(order, .assistant(.init(streaming: true, text: "")))
    change(id) { $0.items.append(spoken) }
    for end in stride(from: 4, to: words.count + 4, by: 4) {
      try await Task.sleep(for: pace / 6)
      let part = words.prefix(end).joined(separator: " ")
      change(id) { chat in
        guard let index = chat.items.firstIndex(where: { $0.id == spoken.id }) else { return }
        chat.items[index].content = .assistant(.init(streaming: end < words.count, text: part))
      }
    }
    change(id) { $0.busy = false }
    (step[id], since[id]) = (nil, now)
    next(id)
  }

  // MARK: À la suite

  /// Envoie la demande suivante, quand rien ne travaille ni n'attend.
  private func next(_ id: String) {
    guard let chat = chats[id], !chat.busy, chat.requests.isEmpty, let queue = queues[id], queue.hold == nil, let item = queue.items.first else { return }
    line(id) { $0.items.removeFirst() }
    said(id, SendMessage(files: item.files, images: item.images, text: item.text))
  }

  @discardableResult private func line(_ id: String, _ body: (inout Queue) -> Void) -> Queue {
    var queue = queues[id] ?? Queue(items: [])
    body(&queue)
    if queue.items.isEmpty { queue.hold = nil }
    queues[id] = queue
    if let index = sessions.firstIndex(where: { $0.id == id }) { (sessions[index].queued, sessions[index].queueHold) = (queue.items.count, queue.hold) }
    announce(.chat, id)
    announce(.sessions, id)
    return queue
  }

  // MARK: Réactions

  /// Deux contrôles passés et un qui manque, dans la session des factures.
  private func proven(_ id: String) -> Proofs {
    guard id == "demo-4", chats[id]?.busy != true else { return Proofs(items: []) }
    let at = now - 120_000
    return Proofs(changedAtMs: at - 60_000, items: [
      Proof(atMs: at, failed: 0, kind: .tests, label: "npm test", partial: false, passed: 42, skipped: 1, state: .passed),
      Proof(atMs: at, kind: .types, label: "npm run typecheck", partial: false, state: .passed),
      Proof(atMs: checked.contains(id) ? now : nil, kind: .lint, label: checked.contains(id) ? "npm run lint" : nil, partial: false, state: checked.contains(id) ? .passed : .notRun),
    ])
  }

  /// L'agent lit le PDF ; ici, le nom suffit à montrer les deux cas.
  private static func reading(_ name: String) -> FileText? {
    guard name.lowercased().hasSuffix(".pdf") else { return nil }
    return name.lowercased().contains("scan") ? .missing : .extracted
  }

  func said(_ id: String, _ message: SendMessage) {
    count += 1
    since[id] = now
    // Comme l'agent : les chemins des fichiers suivent le texte.
    let paths = message.files.flatMap { file in
      let name = dropped[file] ?? tr("fichier")
      let path = "/home/demo/.local/state/merja/files/\(id)/\(file)/\(name)"
      switch Self.reading(name) {
      case .extracted: return [path + ".md", path + Attached.original[0]]
      case .missing: return [path + Attached.unread[0]]
      default: return [path]
      }
    }
    let text = ([message.text].filter { !$0.isEmpty } + paths).joined(separator: "\n")
    change(id) { chat in
      chat.busy = true
      chat.items.append(self.item((chat.items.last?.order ?? 0) + 1, .user(.init(images: message.images.count, text: text))))
    }
    _ = Task {
      try await Task.sleep(for: pace)
      if id == Self.visitor { return askInTerminal(id) }
      if let lead = sessions.first(where: { $0.id == id }), lead.team, !sessions.contains(where: { $0.lead == id }) {
        return try await gather(around: lead)
      }
      let order = (chats[id]?.items.last?.order ?? 0) + 1
      count += 1
      step[id] = LiveStep(action: .read, text: "README.md")
      change(id) { $0.items.append(self.item(order, .tool(self.tool(.read, "Read", "README.md", .running)))) }
      try await Task.sleep(for: pace * 2)
      change(id) { Self.settle(&$0) }
      try await speak(id, tr("Ceci est la démonstration : aucun agent ne tourne et rien n’est envoyé.\n\nAvec votre serveur, Claude Code ou Codex répondrait ici, et vous suivriez son travail étape par étape."))
    }
  }

  private func answered(_ id: String, _ request: String, _ reply: ChatReply) throws {
    guard let ask = chats[id]?.requests.first(where: { $0.id == request }) else { throw Failure("request_closed") }
    if ask.terminal { throw Failure("terminal_only") }
    var allowed = true
    if case .choice(let choice) = reply {
      switch ask.content {
      case .approval(let content): allowed = content.choices.first { $0.id == choice.id }?.effect.allows ?? false
      case .plan(let content): allowed = content.choices.first { $0.id == choice.id }?.effect.allows ?? false
      default: break
      }
    }
    if case .dismiss = reply { allowed = false }
    since[id] = now
    change(id) { chat in
      chat.requests.removeAll { $0.id == request }
      Self.settle(&chat, allowed ? .done : .denied)
      if case .approval(let content) = ask.content, allowed, let index = chat.items.lastIndex(where: { if case .tool = $0.content { true } else { false } }), case .tool(var tool) = chat.items[index].content {
        tool.files = content.tool.files
        chat.items[index].content = .tool(tool)
      }
    }
    _ = Task {
      try await Task.sleep(for: pace)
      try await speak(id, allowed ? tr("C’est fait. Je continue avec la suite et je vous préviens dès que les tests sont passés.") : tr("Très bien, je n’y touche pas. Dites-moi comment vous préférez avancer."))
    }
  }

  private func live() -> Live {
    let lines = sessions.compactMap { session -> LiveLine? in
      // Un agent reconnu au repos ne prend pas de place sur l'île.
      guard session.state == .running, let chat = chats[session.id], session.id != Self.visitor || chat.busy || !chat.requests.isEmpty else { return nil }
      // Un sous-agent qui travaille encore compte, comme pour l'agent.
      // Qui attend reprendra, comme pour l'agent.
      let works = chat.busy || session.waits > 0 || session.agents.contains { $0.state == .running }
      let mood: LiveMood = !chat.requests.isEmpty ? .asking : works ? .working : .done
      var tasks: LiveTasks?
      if mood == .working, let list = WorkSummary(chat.items).tasks.nonEmpty {
        tasks = LiveTasks(current: list.first { $0.state == .active }?.label, done: list.count { $0.state == .done }, total: list.count)
      }
      return LiveLine(
        agents: session.agents.count { $0.state == .running }, folder: chosenName(of: session) ?? session.place, kind: session.kind, mood: mood,
        name: session.name, session: session.id, sinceMs: since[session.id] ?? now, step: mood == .done ? nil : step[session.id],
        tasks: tasks, workedMs: mood == .done ? 48_000 : nil)
    }
    let rank: [LiveMood] = [.asking, .working, .limited, .done]
    let sorted = lines.sorted { (rank.firstIndex(of: $0.mood) ?? 9, -$0.sinceMs) < (rank.firstIndex(of: $1.mood) ?? 9, -$1.sinceMs) }
    let waiting = lines.count { $0.mood == .asking }
    let asking = sorted.last { $0.mood == .asking }
    let ask = asking.flatMap { line in
      chats[line.session]?.requests.first.map { LiveAsk(atMs: $0.atMs, content: $0.content.brief, others: waiting - 1, request: $0.id, session: line.session) }
    }
    return Live(
      ask: ask, atMs: now, lines: Array(sorted.prefix(4)), more: max(0, sorted.count - 4), server: "atelier",
      waiting: waiting, working: lines.count { $0.mood == .working })
  }

  // MARK: Routes

  func answer(_ value: some Encodable) throws -> Data { try MerjaAPI.encoder.encode(value) }

  /// Seul le projet principal a du travail en cours.
  private func changes(_ id: String, _ folder: String?) throws -> Changes {
    guard folder == nil, id == "projet-atelier-velo" else {
      let copy = copies.first { $0.path == folder }
      return Changes(branch: copy?.branch ?? "main", files: [], truncated: false, unfinished: false)
    }
    var changes = try load("changes-atelier-velo", Changes.self)
    changes.files.removeAll { saved.contains($0.path) }
    changes.head = commit?.hash ?? changes.head
    return changes
  }

  private func summary(_ git: GitSummary?, _ commit: GitCommit) throws -> GitSummary? {
    guard var git else { return nil }
    let left = try changes("projet-atelier-velo", nil).files
    (git.staged, git.modified, git.untracked) = (0, left.count { $0.change != .untracked }, left.count { $0.change == .untracked })
    (git.head, git.lastCommit) = (commit.shortHash, commit)
    return git
  }

  public func send(_ request: WireRequest) async throws -> Data {
    try start()
    if pace > .zero { try await Task.sleep(for: pace / 12) }
    func body<T: Decodable>(_ type: T.Type) throws -> T { try MerjaAPI.decode(type, from: request.body ?? Data()) }
    let path = request.path.split(separator: "/").dropFirst().map { String($0).removingPercentEncoding ?? String($0) }
    let id = path.count > 1 ? path[1] : ""
    if let data = try effortAnswer(request, path) ?? waitsAnswer(request, path) ?? carryAnswer(request, path) ?? features(request, path) ?? agentAnswer(request, path) ?? deskAnswer(request, path) { return data }

    switch (request.method, path.first ?? "", path.count) {
    case ("GET", "sessions", 1): return try answer(sessions)
    case ("GET", "live", _): return try answer(live())
    case ("POST", "pairing", _): return try answer(DeviceCredentials(deviceId: "demo", token: "demo"))
    case ("POST", "sessions", 1): return try answer(open(body(CreateSession.self)))
    case (_, "sessions", _): return try session(request, id, Array(path.dropFirst(2)))
    case ("GET", "projects", 1):
      guard commit != nil || !desk.projects.isEmpty else { return try recorded("projects") }
      var projects = try load("projects", [Project].self) + desk.projects
      guard let commit else { return try answer(projects) }
      for index in projects.indices where projects[index].name == "atelier-velo" { projects[index].git = try summary(projects[index].git, commit) }
      return try answer(projects)
    case ("GET", "projects", 2):
      var project = try load("project-\(id.dropFirst(7))", ProjectDetail.self)
      project.worktrees += opened(in: project.name)
      project.worktrees.removeAll { removed.contains($0.path) }
      if let commit, project.name == "atelier-velo" {
        project.git = try summary(project.git, commit)
        project.files.removeAll { saved.contains($0.path) }
      }
      return try answer(project)
    case ("GET", "projects", 3) where path[2] == "worktrees": return try answer(worktrees(id))
    case ("PUT", "projects", 4) where path[2] == "worktrees" && path[3] == "label":
      let folder = request.query["path"] ?? ""
      guard try worktrees(id).worktrees.contains(where: { $0.path == folder }) else { throw Failure("copy_not_found") }
      let wanted = try body(WorktreeLabel.self)
      func kept(_ text: String?) -> String? {
        let written = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return written.isEmpty ? nil : written
      }
      labels[folder] = WorktreeLabel(name: kept(wanted.name), note: kept(wanted.note))
      announce(.projects)
      return Data()
    case ("DELETE", "projects", 3):
      let copy = request.query["path"] ?? ""
      guard !sessions.contains(where: { $0.isInside(copy) }) else { throw Failure("copy_in_use") }
      removed.insert(copy)
      announce(.projects)
      return try answer(RemovedCopy())
    case ("GET", "projects", 3) where path[2] == "changes": return try answer(changes(id, request.query["folder"]))
    case ("POST", "projects", 3) where path[2] == "commit":
      let wanted = try body(CommitChanges.self)
      let now = try changes(id, request.query["folder"])
      guard now.head == wanted.head, wanted.files.allSatisfy({ file in now.files.contains { $0.path == file.path && $0.stamp == file.stamp } }) else { throw Failure("changes_moved") }
      saved.formUnion(wanted.files.map(\.path))
      let hash = "5e1f0c\(saved.count)"
      let made = GitCommit(author: "Camille", committedAtMs: self.now, hash: hash, shortHash: hash, subject: wanted.message.split(separator: "\n").first.map(String.init) ?? "")
      commit = made
      announce(.projects)
      return try answer(made)
    case ("GET", "projects", 3) where path[2] == "weight": return try answer((weights[id] ?? DemoWeight()).read(now))
    case ("POST", "projects", 3) where path[2] == "weight":
      weights[id, default: DemoWeight()].measured = now
      return try answer(weights[id, default: DemoWeight()].read(now))
    case ("PUT", "projects", 3) where path[2] == "cuts":
      weights[id, default: DemoWeight()].cut(try MerjaAPI.decode(SetCuts.self, from: request.body ?? Data()), now)
      return try answer(weights[id, default: DemoWeight()].read(now))
    case ("GET", "projects", 3): return try recorded("\(path[2])-\(id.dropFirst(7))")
    case ("GET", "projects", 4):
      guard let number = Int(path[3]), merged.contains(number) else { return try recorded("pull-\(path[3])") }
      var pull = try load("pull-\(number)", PullDetail.self)
      pull.state = .merged
      return try answer(pull)
    case ("GET", "pulls", _):
      var pulls = try load("pulls", Pulls.self)
      for index in pulls.repositories.indices { pulls.repositories[index].pulls.removeAll { merged.contains($0.number) } }
      return try answer(pulls)
    case ("POST", "projects", _):
      if path.last == "merge", let number = path.dropLast().last.flatMap({ Int($0) }) {
        merged.insert(number)
        return try answer(Merged(pending: false, state: .merged))
      }
      return Data()
    case ("GET", "accounts", _): return try answer(accounts())
    case ("POST", "accounts", 1):
      let added = try body(AddAccount.self)
      var accounts = try accounts()
      let folder = added.configDir ?? "/home/demo/.\(added.tool.rawValue)-\(accounts.accounts.count)"
      guard !accounts.accounts.contains(where: { $0.configDir == folder }) else { throw Failure("account_exists") }
      count += 1
      let account = Account(configDir: folder, default: false, id: "demo-account-\(count)", label: added.label, login: added.configDir == nil ? .loggedOut : .loggedIn, tool: added.tool)
      accounts.accounts.append(account)
      accounts.detected.removeAll { $0.configDir == folder }
      declared = accounts
      announce(.accounts)
      return try answer(accounts)
    case ("PATCH", "accounts", 2):
      var accounts = try accounts()
      guard let index = accounts.accounts.firstIndex(where: { $0.id == id }) else { throw Failure("account_not_found") }
      accounts.accounts[index].label = try body(RenameAccount.self).label
      declared = accounts
      announce(.accounts)
      return try answer(accounts.accounts[index])
    case ("DELETE", "accounts", 2):
      var accounts = try accounts()
      guard let index = accounts.accounts.firstIndex(where: { $0.id == id && !$0.default }) else { throw Failure("account_not_found") }
      let gone = accounts.accounts.remove(at: index)
      accounts.detected.append(DetectedAccount(configDir: gone.configDir, label: gone.label, tool: gone.tool))
      declared = accounts
      announce(.accounts)
      return Data()
    case ("POST", "usage", 2):
      announce(.usage)
      return Data()
    case ("GET", "usage", _): return try answer(usage())
    case ("POST", "voice", _): return try answer(Transcript(text: tr("Ajoute aussi les horaires du samedi.")))
    case ("PUT", "voice", _):
      let chosen = try body(SetVoice.self)
      voice.voice = Voice(hasKey: chosen.key != nil, language: chosen.language, model: chosen.model, service: chosen.service, url: chosen.url ?? "")
      return try answer(voice)
    case ("DELETE", "voice", _):
      voice.voice = nil
      return try answer(voice)
    case ("GET", "voice", _): return try answer(voice)
    case ("GET", "push", _): return try answer(push)
    case ("PUT", "push", _):
      if id == "key" {
        let key = try body(PushKey.self)
        push.key = PushKeyInfo(keyId: key.keyId, teamId: key.teamId)
      } else { push.registered = true }
      return Data()
    case ("DELETE", "push", _):
      if id == "key" { push.key = nil }
      return Data()
    case ("POST", "push", _):
      let outcome = PushOutcome(accepted: false, atMs: now, reason: tr("Démonstration"))
      push.last = outcome
      return try answer(outcome)
    case ("GET", _, 1): return try recorded(path[0])
    default: throw Failure("not_found")
    }
  }

  private func session(_ request: WireRequest, _ id: String, _ rest: [String]) throws -> Data {
    func body<T: Decodable>(_ type: T.Type) throws -> T { try MerjaAPI.decode(type, from: request.body ?? Data()) }
    guard let index = sessions.firstIndex(where: { $0.id == id }) else { throw Failure("session_not_found") }
    switch (request.method, rest.first, rest.count) {
    case ("GET", nil, _): return try answer(sessions[index])
    case ("DELETE", nil, _):
      sessions.remove(at: index)
      chats[id] = nil
      desk.doors[id] = nil
      announce(.sessions, id)
      return Data()
    case ("GET", "screen", _):
      return try answer(ScreenText(alternate: false, cols: 60, cursorVisible: true, cursorX: 0, cursorY: 0, history: 0, position: 0, rows: 32, text: doorScreen(id) ?? ""))
    case ("PATCH", nil, _):
      // `null` rend le titre automatique : ici, le nom de l'outil.
      sessions[index].name = try body(RenameSession.self).name ?? sessions[index].toolName
    case ("POST", "reopen", _):
      sessions[index].state = .running
      sessions[index].working = false
      chats[id]?.state = .ready
      announce(.chat, id)
    case ("POST", "account", _):
      sessions[index].accountId = try body(SwitchAccount.self).accountId
      sessions[index].limited = false
    case ("GET", "chat", 1):
      guard var chat = chats[id] else { throw Failure("chat_unavailable") }
      chat.full = true
      return try answer(chat)
    case ("GET", "chat", 2): return try recorded("commands")
    case ("GET", "chat", 3): return try recorded("chat-\(id)-\(rest[2])")
    case ("GET", "proofs", 1): return try answer(proven(id))
    case ("POST", "proofs", 2):
      count += 1
      checked.insert(id)
      let item = QueuedMessage(atMs: now, id: "demo-queued-\(count)", text: "Merja : lance ces contrôles, sans rien modifier d'autre, puis donne leurs résultats : lint.") // fr : demande écrite par l’agent dans la conversation
      line(id) { $0.items.append(item) }
      next(id)
      return try answer(queues[id] ?? Queue(items: []))
    case ("GET", "queue", 1): return try answer(queues[id] ?? Queue(items: []))
    case ("POST", "queue", 1):
      let message = try body(AddToQueue.self)
      count += 1
      let item = QueuedMessage(atMs: now, files: message.files, id: "demo-queued-\(count)", images: message.images, resume: message.resume, text: message.text)
      let queue = line(id) { $0.items.insert(item, at: message.resume ? 0 : $0.items.count) }
      next(id)
      return try answer(queue)
    case ("PUT", "queue", 1):
      let paused = try body(SetQueue.self).paused
      let queue = line(id) { $0.hold = paused ? .paused : nil }
      next(id)
      return try answer(queue)
    case ("DELETE", "queue", 2):
      guard queues[id]?.items.contains(where: { $0.id == rest[1] }) == true else { throw Failure("queued_message_not_found") }
      return try answer(line(id) { $0.items.removeAll { $0.id == rest[1] } })
    case ("POST", "images", 1):
      count += 1
      return try answer(SavedImage(id: "demo-image-\(count)", path: ""))
    case ("POST", "files", 1):
      count += 1
      // 32 chiffres hexadécimaux, comme l'agent.
      let file = String(repeating: "0", count: 32 - String(count).count) + String(count)
      let name = request.query["name"] ?? tr("fichier")
      dropped[file] = name
      return try answer(SavedFile(id: file, name: name, size: request.body?.count ?? 0, text: Self.reading(name)))
    case ("POST", "chat", 2):
      if rest[1] == "messages" {
        let message = try body(SendMessage.self)
        // Écrire autre chose ferme la carte, comme chez l'agent.
        settleTopic(id)
        if message.text.lowercased().contains(tr("sujet")) { propose(id, message.text) } else { said(id, message) }
      } else {
        change(id) { chat in
          Self.settle(&chat, .stopped)
          chat.busy = false
          chat.items.append(self.item((chat.items.last?.order ?? 0) + 1, .notice(.init(kind: .interrupted))))
        }
        (step[id], since[id]) = (nil, now)
        line(id) { $0.hold = .paused }
      }
      return Data()
    case ("POST", "chat", 3):
      try answered(id, rest[2], body(ChatReply.self))
      return Data()
    default: throw Failure("not_found")
    }
    announce(.sessions, id)
    return try answer(sessions[index])
  }

  func open(_ request: CreateSession) throws -> Session {
    count += 1
    var session = sessions[0]
    session.id = "demo-new-\(count)"
    session.name = request.name ?? request.kind.toolName
    (session.kind, session.assistant, session.accountId) = (request.kind, request.assistant, request.accountId)
    session.cwd = request.cwd ?? "/home/demo"
    (session.model, session.effort) = (request.model, request.effort ?? (request.kind == .claude ? "medium" : request.kind == .codex ? "high" : nil))
    (session.projectPath, session.lead, session.team) = (nil, nil, request.team)
    if let copy = request.copy {
      let written = copy.name?.trimmingCharacters(in: .whitespaces) ?? ""
      settle(&session, in: written.isEmpty ? "merja-\(count)" : written)
      if !written.isEmpty { session.name = written }
    }
    (session.state, session.working, session.waiting, session.agents) = (.running, request.kind.talks ? false : nil, false, [])
    (session.createdAtMs, session.lastActivityMs, session.title) = (now, now, nil)
    sessions.insert(session, at: 0)
    if request.kind.talks {
      chats[session.id] = Chat(agents: [], busy: false, epoch: "demo-\(count)", full: true, hasEarlier: false, items: [], removed: [], requests: [], revision: 1, state: .ready)
      since[session.id] = now
    }
    if let origin = request.continues { continued(&session, from: origin) }
    announce(.sessions, session.id)
    if let prompt = request.prompt, request.kind.talks { said(session.id, SendMessage(files: [], images: [], text: prompt)) }
    return session
  }

  // MARK: Copies et équipe

  /// Comme l'agent : l'état en cours porte le nom choisi du dossier de travail.
  private func chosenName(of session: Session) -> String? {
    labels.filter { session.isInside($0.key) }.max { $0.key.count < $1.key.count }?.value.name
  }

  private func opened(in project: String) -> [Worktree] { copies.filter { $0.path.hasPrefix("\(Self.shelf)/\(project)-") } }

  /// Ceux de l'enregistrement, avec ce que la visite a ouvert, retiré et nommé.
  private func worktrees(_ id: String) throws -> Worktrees {
    let name = String(id.dropFirst(7))
    var found = try load("worktrees-\(name)", Worktrees.self)
    found.worktrees += opened(in: name).map { WorktreeDetail(branch: $0.branch, main: false, path: $0.path, ours: true) }
    found.worktrees.removeAll { removed.contains($0.path) }
    let paths = found.worktrees.map(\.path)
    for index in found.worktrees.indices {
      let path = found.worktrees[index].path
      // La session va au dossier le plus profond qui la contient.
      found.worktrees[index].sessions = sessions.filter { session in paths.filter(session.isInside).max { $0.count < $1.count } == path }.map(\.id)
      if let label = labels[path] { (found.worktrees[index].name, found.worktrees[index].note) = (label.name, label.note) }
    }
    return found
  }

  private static let shelf = "/home/demo/worktrees"

  /// Donne à la session sa copie du projet où elle devait s'ouvrir. Rend la branche.
  @discardableResult private func settle(_ session: inout Session, in name: String) -> String {
    let plain = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    let branch = plain.split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
    let project = session.projectPath ?? session.cwd
    session.projectPath = project
    session.cwd = "\(Self.shelf)/\(Format.name(of: project))-\(branch)"
    copies.append(Worktree(branch: branch, main: false, path: session.cwd))
    announce(.projects)
    return branch
  }

  /// Celle qui dirige confie deux pages, puis apprend que chacune est finie.
  private func gather(around lead: Session) async throws {
    let pages = [
      (name: tr("Page des tarifs"), file: "tarifs", ask: tr("Écris la page des tarifs."), ready: tr("La page des tarifs est prête, dans un commit de sa branche.")),
      (name: tr("Page de contact"), file: "contact", ask: tr("Écris la page de contact."), ready: tr("La page de contact est prête, dans un commit de sa branche.")),
    ]
    for (index, page) in pages.enumerated() {
      let name = page.name
      var member = lead
      (member.id, member.name, member.lead, member.team) = ("\(lead.id)-\(index)", name, lead.id, false)
      (member.working, member.waiting, member.queued, member.createdAtMs, member.lastActivityMs) = (true, false, 0, now, now)
      let branch = settle(&member, in: name)
      chats[member.id] = Chat(agents: [], busy: true, epoch: "demo", full: true, hasEarlier: false, items: [
        item(1, .user(.init(images: 0, text: page.ask))),
        item(2, .tool(tool(.edit, "Edit", "src/pages/\(page.file).astro", .running))),
      ], removed: [], requests: [], revision: 1, state: .ready)
      (since[member.id], step[member.id]) = (now, LiveStep(action: .edit, text: name))
      sessions.append(member)
      announce(.sessions, member.id)
      let id = member.id
      _ = Task {
        try await Task.sleep(for: pace * (12 + 8 * index))
        finish(id, page.ready)
        try await Task.sleep(for: pace * 2)
        guard chats[lead.id] != nil else { return }
        let notice = QueuedMessage(atMs: now, id: "\(id)-fin", text: "Merja : « \(name) » a rendu la main (branche \(branch)).") // fr : message écrit par l’agent dans la conversation
        line(lead.id) { $0.items.append(notice) }
        next(lead.id)
      }
    }
    try await speak(lead.id, tr("Je confie deux pages à deux agents, chacun dans sa copie du projet. Je relis leur travail dès qu’ils ont fini."))
  }

  /// Un second compte, pour que le conseil ait un choix à faire.
  private func accounts() throws -> Accounts {
    if let declared { return declared }
    var accounts = try load("accounts", Accounts.self)
    if var second = accounts.accounts.first(where: { $0.tool == .claude }) {
      (second.id, second.label, second.default, second.plan) = ("claude-atelier", tr("Atelier"), false, "pro")
      accounts.accounts.insert(second, at: 1)
    }
    if let codex = accounts.accounts.firstIndex(where: { $0.tool == .codex }) { accounts.accounts[codex].login = .loggedIn }
    accounts.detected = [DetectedAccount(configDir: "/home/demo/.claude-perso", label: "perso", tool: .claude)]
    return accounts
  }

  func isCodex(account id: String) -> Bool { (try? accounts())?.accounts.contains { $0.id == id && $0.tool == .codex } ?? false }

  func connect(account id: String) {
    guard var accounts = try? accounts(), let index = accounts.accounts.firstIndex(where: { $0.id == id }) else { return }
    accounts.accounts[index].login = .loggedIn
    accounts.accounts[index].loginExpiresAtMs = now + 30 * 86_400_000
    declared = accounts
    announce(.accounts)
  }

  private func usage() throws -> Usage {
    var usage = try load("usage", Usage.self)
    // Une conversation longue, pour voir ce que Merja en propose.
    for index in usage.sessions.indices where usage.sessions[index].sessionId == Self.long {
      usage.sessions[index].contextTokens = 182_000
      usage.sessions[index].cacheExpiresAtMs = now + 3_600_000
    }
    if var second = usage.accounts.first(where: { $0.tool == .claude }) {
      second.accountId = "claude-atelier"
      second.daily = second.daily.enumerated().filter { $0.offset % 3 == 0 }.map(\.element)
      if var limits = second.rateLimits {
        for index in limits.limits.indices { limits.limits[index].usedPercent = index == 0 ? 12 : 31 }
        second.rateLimits = limits
      }
      usage.accounts.insert(second, at: 1)
    }
    return usage
  }

  // MARK: Flux

  public func open(_ request: WireRequest) async throws -> any WireSocket {
    try start()
    count += 1
    let number = count
    let (stream, output) = AsyncStream<WireMessage>.makeStream()
    guard request.path.hasSuffix("/stream") else {
      listeners[number] = output
      return DemoSocket(stream: stream, output: output) { _ in }
    }
    let id = request.path.split(separator: "/").dropFirst(2).first.map(String.init) ?? ""
    if request.path.hasPrefix("/v1/ports/") {
      let tongue = Tongue.current
      let page = tongue == .fr ? folder.appending(path: "site.html") : localized("site", ".html", tongue)
      let site = try String(contentsOf: page, encoding: .utf8)
      let visit = DemoVisit()
      return DemoSocket(stream: stream, output: output) { data in
        guard let answer = await visit.answer(data, site) else { return }
        output.yield(.data(answer))
        output.finish()
      }
    }
    let columns = request.query["cols"].flatMap(Int.init) ?? 60
    let rows = request.query["rows"].flatMap(Int.init) ?? 32
    let hello = ServerMessage.hello(.init(cols: columns, epoch: "demo", resumed: false, rows: rows, sessionId: id))
    let clear = ServerMessage.snapshot(.init(cols: columns, rows: rows))
    for message in [hello, clear] { output.yield(.text(String(decoding: try MerjaAPI.encoder.encode(message), as: UTF8.self))) }
    output.yield(.data(TerminalFrame(kind: .snapshot, position: 0, bytes: Data("\u{1b}[H\u{1b}[2J\(screen(id, columns))".utf8)).encoded))
    return DemoSocket(stream: stream, output: output) { data in await self.type(id, data, output) }
  }

  /// Ce que montrerait le terminal, à la largeur de cet écran.
  private func screen(_ id: String, _ columns: Int) -> String {
    if let door = doorScreen(id) { return door.replacing("\n", with: "\r\n") }
    struct Screen: Decodable { var screen: Data }
    guard let chat = chats[id] else {
      return (try? load("screen-\(id)", Screen.self).screen).map { String(decoding: $0, as: UTF8.self) + " " } ?? Self.shell
    }
    var lines = ["", "\u{1b}[1m\(tr("Démonstration"))\u{1b}[0m \u{1b}[2m\(tr("rien n’est exécuté"))\u{1b}[0m", ""]
    for item in chat.items {
      switch item.content {
      case .user(let said): lines += Self.wrap(said.text, columns, "\u{1b}[36m>\u{1b}[0m") + [""]
      case .assistant(let said): lines += Self.wrap(said.text, columns, "\u{1b}[32m●\u{1b}[0m") + [""]
      case .tool(let tool): lines += Self.wrap(tool.title ?? LiveStep(action: tool.action, text: tool.subject).sentence, columns, "\u{1b}[34m●\u{1b}[0m") + [""]
      default: break
      }
    }
    return lines.joined(separator: "\r\n") + "\r\n" + Self.prompt
  }

  private static let prompt = "\u{1b}[36m>\u{1b}[0m "
  private static let shell = "\u{1b}[36m~\u{1b}[0m $ "

  /// Coupe aux espaces. La suite s'aligne sous le texte, pas sous la marque.
  static func wrap(_ text: String, _ columns: Int, _ mark: String) -> [String] {
    let width = max(12, columns - 2)
    var lines: [String] = []
    for paragraph in text.split(separator: "\n") {
      var line = ""
      for word in paragraph.split(separator: " ") {
        if !line.isEmpty, line.count + 1 + word.count > width {
          lines.append(line)
          line = ""
        }
        line += line.isEmpty ? String(word) : " \(word)"
      }
      lines.append(line)
    }
    return lines.enumerated().map { ($0 == 0 ? mark : " ") + " " + $1 }
  }

  /// Un écho, et une réponse à Entrée : assez pour essayer le clavier.
  private func type(_ id: String, _ data: Data, _ output: AsyncStream<WireMessage>.Continuation) {
    func write(_ text: String) { output.yield(.data(TerminalFrame(kind: .output, position: 0, bytes: Data(text.utf8)).encoded)) }
    let text = String(decoding: data, as: UTF8.self)
    if text == "\r", desk.doors[id] != nil {
      openDoor(id)
      write("\r\n\(tr("Connexion réussie"))\r\n")
    } else if text == "\r" {
      let line = typed[id] ?? ""
      typed[id] = ""
      let next = chats[id] == nil ? Self.shell : Self.prompt
      write(line.isEmpty ? "\r\n\(next)" : "\r\n\u{1b}[2m\(tr("Démonstration : « \(line) » n’a pas été exécuté"))\u{1b}[0m\r\n\(next)")
    } else if text == "\u{7f}" {
      if typed[id]?.isEmpty == false {
        typed[id]?.removeLast()
        write("\u{8} \u{8}")
      }
    } else if !text.contains("\u{1b}") {
      typed[id, default: ""] += text
      write(text)
    }
  }
}

/// Une connexion vers l'app de démonstration : une demande, sa page, et c'est fini.
private actor DemoVisit {
  private var asked = Data()

  func answer(_ part: Data, _ site: String) -> Data? {
    asked.append(part)
    guard let end = asked.firstRange(of: Data("\r\n\r\n".utf8)) else { return nil }
    let path = String(decoding: asked[..<end.lowerBound], as: UTF8.self).split(separator: " ").dropFirst().first ?? "/"
    let page: String? = switch path {
    case "/": site
    case "/tarifs": site.replacingOccurrences(of: "data-page=\"accueil\"", with: "data-page=\"tarifs\"")
    default: nil
    }
    let body = Data((page ?? tr("Introuvable")).utf8)
    let head = "HTTP/1.1 \(page == nil ? "404 Not Found" : "200 OK")\r\nContent-Type: \(page == nil ? "text/plain" : "text/html"); charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
    return Data(head.utf8) + body
  }
}

private final class DemoSocket: WireSocket {
  private let box: Box
  private let output: AsyncStream<WireMessage>.Continuation
  private let typed: @Sendable (Data) async -> Void

  init(stream: AsyncStream<WireMessage>, output: AsyncStream<WireMessage>.Continuation, typed: @escaping @Sendable (Data) async -> Void) {
    (box, self.output, self.typed) = (Box(stream), output, typed)
  }

  func receive() async throws -> WireMessage {
    guard let message = await box.next() else { throw CancellationError() }
    return message
  }
  func send(_ message: WireMessage) async throws { if case .data(let data) = message { await typed(data) } }
  func ping() async throws {}
  func close() { output.finish() }

  private actor Box {
    private let stream: AsyncStream<WireMessage>
    init(_ stream: AsyncStream<WireMessage>) { self.stream = stream }
    func next() async -> WireMessage? { for await message in stream { return message }; return nil }
  }
}

extension Array {
  var nonEmpty: Self? { isEmpty ? nil : self }
}

extension RequestContent {
  /// La même demande, telle que l'agent la résume pour la Dynamic Island.
  public var brief: LiveAskContent {
    switch self {
    case .approval(let ask):
      let files = ask.tool.files
      return .approval(.init(
        action: ask.tool.action, added: files.isEmpty ? nil : files.reduce(0) { $0 + $1.added }, choices: ask.choices, partial: false,
        removed: files.isEmpty ? nil : files.reduce(0) { $0 + $1.removed }, subject: ask.tool.subject, title: ask.tool.title, tool: ask.tool.name))
    case .questions(let ask):
      guard let first = ask.questions.first else { return .unknown }
      return .question(.init(id: first.id, options: first.options.map(\.label), partial: ask.questions.count > 1 || first.multiple, text: first.question))
    case .folder(let ask): return .folder(.init(choices: ask.choices, path: ask.path))
    case .plan(let ask): return .plan(.init(choices: ask.choices, excerpt: String(ask.plan.prefix(140)), partial: true))
    case .unknown: return .unknown
    }
  }
}
#endif
