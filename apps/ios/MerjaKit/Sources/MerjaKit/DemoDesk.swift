#if !os(watchOS)
import Foundation

/// Ce que la visite change aux outils, aux skills, aux connexions et aux réglages.
struct DemoDesk {
  var jobs: [String: Job] = [:]
  var updatesAlone = true
  var trustsFolders = false
  var lightCaptures = true
  var assistants: [Assistant]?
  var library: Library?
  var connections: McpCheck?
  var findings: [Finding]?
  var roots: [String]?
  var projects: [Project] = []
  /// Terminaux ouverts pour une connexion.
  var doors: [String: SignIn] = [:]
}

extension DemoServer {
  /// `nil` : la demande est pour le reste de la démonstration.
  func deskAnswer(_ request: WireRequest, _ path: [String]) throws -> Data? {
    func body<T: Decodable>(_ type: T.Type) throws -> T { try MerjaAPI.decode(type, from: request.body ?? Data()) }
    let first = path.first ?? ""
    switch (request.method, first, path.count) {
    case ("GET", "jobs", 2):
      guard let job = desk.jobs[path[1]] else { throw Failure("not_found") }
      return try answer(job)
    case ("GET", "tools", 2) where path[1] == "captures": return try answer(LightCaptures(enabled: desk.lightCaptures))
    case ("PUT", "tools", 2) where path[1] == "captures":
      desk.lightCaptures = try body(LightCaptures.self).enabled
      return request.body
    case ("GET", "tools", 2): return try answer(AutoUpdate(enabled: desk.updatesAlone))
    case ("PUT", "tools", 2):
      desk.updatesAlone = try body(AutoUpdate.self).enabled
      return request.body
    case ("GET", "folders", 2): return try answer(TrustFolders(enabled: desk.trustsFolders))
    case ("PUT", "folders", 2):
      desk.trustsFolders = try body(TrustFolders.self).enabled
      return request.body
    case ("GET", "assistants", 1): return try answer(assistants())
    case ("POST", "assistants", 3): return try answer(install(assistant: path[1]))
    case ("GET", "roots", 1): return try answer(Roots(roots: roots()))
    case ("PUT", "roots", 1):
      desk.roots = try body(Roots.self).roots
      return request.body
    case ("POST", "projects", 1): return try answer(create(body(CreateProject.self)))
    case ("GET", "projects", 2):
      guard let made = desk.projects.first(where: { $0.id == path[1] }) else { return nil }
      return try answer(ProjectDetail(git: made.git, id: made.id, name: made.name, path: made.path, files: [], filesTruncated: false, worktrees: []))
    case ("GET", "advice", 1): return try answer(Advice(findings: findings()))
    case ("POST", "advice", 3):
      desk.findings = try findings().filter { $0.id != path[1] }
      return Data()

    case ("POST", "accounts", 3): return try answer(door(.account(path[1]), tr("Connexion")))
    case ("POST", "github", 2) where path[1] == "login": return try answer(door(.github, "GitHub"))
    case ("POST", "config", 3) where path[1] == "mcp" && path[2] == "login":
      let wanted = try body(McpLogin.self)
      return try answer(door(.mcp(account: wanted.accountId, name: wanted.name), wanted.name))

    case ("GET", "library", 1): return try answer(library())
    case ("GET", "library", 2) where path[1] == "bank":
      guard request.query["source"] == "anthropics/skills" else { throw Failure("bank_unreachable") }
      return try recorded("bank")
    case ("GET", "library", 2): return try answer(skill(request.query["path"] ?? ""))
    case ("POST", "library", 2):
      let wanted = try body(InstallSkill.self)
      let found = try skill(wanted.path)
      var library = try library()
      library.installed.removeAll { $0.source == wanted.source && $0.path == wanted.path }
      count += 1
      let made = InstalledSkill(commit: wanted.commit, folders: [], id: "demo-skill-\(count)", installedAtMs: now, modified: false, name: found.name, path: wanted.path, source: wanted.source, tools: wanted.tools, tree: found.tree)
      library.installed.append(made)
      desk.library = library
      return try answer(made)
    case ("DELETE", "library", 3):
      var library = try library()
      library.installed.removeAll { $0.id == path[2] }
      desk.library = library
      return Data()

    case ("GET", "config", 2): return try recorded(path[1])
    case ("GET", "config", 3) where path[1] == "mcp": return try answer(connections())
    case ("POST", "config", 3) where path[1] == "mcp":
      var check = try connections()
      check.checkedAtMs = now
      desk.connections = check
      return try answer(check)
    case ("GET", "config", 3): return try recorded("instruction-\(path[2].split(separator: "-").last ?? "")")
    default: return nil
    }
  }

  private func assistants() throws -> [Assistant] { try desk.assistants ?? load("assistants") }
  private func library() throws -> Library { try desk.library ?? load("library") }
  private func connections() throws -> McpCheck { try desk.connections ?? load("connections") }
  private func findings() throws -> [Finding] { try desk.findings ?? load("advice", Advice.self).findings }
  private func roots() throws -> [String] { try desk.roots ?? load("roots", Roots.self).roots }

  /// Trois skills ont été lues pour de vrai ; les autres se montrent d'après la liste de leur banque.
  private func skill(_ path: String) throws -> SkillPreview {
    let name = path.split(separator: "/").last.map(String.init) ?? ""
    if let read = try? load("skill-\(name)", SkillPreview.self) { return read }
    let bank = try load("bank", BankContent.self)
    guard let listed = bank.skills.first(where: { $0.path == path }) else { throw Failure("bank_unreachable") }
    return SkillPreview(
      commit: bank.commit, content: "# \(listed.name)\n\n\(tr("Contenu de démonstration."))\n", description: listed.description, files: [SkillFile(path: "SKILL.md", program: false, sizeBytes: 160)],
      name: listed.name, path: path, source: bank.source, tree: listed.tree, truncated: false, warnings: [])
  }

  // MARK: Travaux

  private func begin(_ kind: String, _ subject: String, _ command: String, then finish: @escaping @Sendable (isolated DemoServer) -> Void) -> Job {
    count += 1
    let job = Job(command: command, id: "demo-travail-\(count)", kind: kind, output: "", startedAtMs: now, state: .running, subject: subject)
    desk.jobs[job.id] = job
    _ = Task {
      try await Task.sleep(for: pace * 3)
      finish(self)
      settle(job: job.id)
    }
    return job
  }

  private func settle(job id: String) {
    guard var job = desk.jobs[id] else { return }
    (job.state, job.exitCode, job.finishedAtMs, job.output) = (.succeeded, 0, now, tr("Démonstration : rien n’a été installé.\n"))
    desk.jobs[id] = job
    if let data = try? MerjaAPI.encoder.encode(ServerEvent.job(.init(job: job))) { broadcast(data) }
  }

  private func install(assistant id: String) throws -> Job {
    guard let wanted = try assistants().first(where: { $0.id == id }) else { throw Failure("unknown_assistant") }
    return begin("install", id, wanted.installCommand) { server in
      guard var list = try? server.assistants(), let index = list.firstIndex(where: { $0.id == id }) else { return }
      (list[index].installed, list[index].version) = (true, "1.0.0")
      server.desk.assistants = list
    }
  }

  private func create(_ wanted: CreateProject) throws -> CreatedProject {
    let address = wanted.cloneUrl.map { $0.hasSuffix(".git") ? String($0.dropLast(4)) : $0 }
    if let address, !address.contains("/") { throw Failure("invalid_clone_url") }
    let name = wanted.name ?? address?.split(separator: "/").last.map(String.init) ?? ""
    guard !name.isEmpty, !name.contains("/") else { throw Failure("invalid_project_name") }
    let known = try load("projects", [Project].self) + desk.projects
    guard !known.contains(where: { $0.name == name }) else { throw Failure("project_exists") }
    let made = Project(id: "projet-\(name)", name: name, path: "\(wanted.root)/\(name)")
    guard let address else {
      desk.projects.append(made)
      announce(.projects)
      return CreatedProject(path: made.path, projectId: made.id)
    }
    let job = begin("clone", made.id, "git clone \(address)") { server in
      server.desk.projects.append(made)
      server.announce(.projects)
    }
    return CreatedProject(job: job, path: made.path, projectId: made.id)
  }

  // MARK: Connexions

  private func door(_ door: SignIn, _ name: String) throws -> Session {
    let session = try open(CreateSession(cwd: "/home/demo", kind: .shell, name: name))
    desk.doors[session.id] = door
    return session
  }

  /// Ce qu'affiche le terminal d'une connexion, avec les mots des vrais outils.
  func doorScreen(_ id: String) -> String? {
    guard let door = desk.doors[id] else { return nil }
    let lines = switch door {
    case .account(let id) where isCodex(account: id): ["1. Open this link in your browser", "   https://auth.example.com/codex/device", "", "2. Enter this one-time code", "   DEMO-MERJA", ""]
    case .github: ["! First copy your one-time code: DEMO-2026", "Press Enter to open github.com in your browser...", ""]
    default: ["If the browser didn't open, visit:", "https://auth.example.com/authorize?client=demo", "", "Paste code here if prompted > "]
    }
    return lines.joined(separator: "\n")
  }

  /// Entrée, ou le temps de recopier un code : la connexion aboutit.
  func openDoor(_ id: String) {
    guard let door = desk.doors[id] else { return }
    switch door {
    case .account(let account): connect(account: account)
    case .mcp(let account, let name):
      guard var check = try? connections() else { return }
      for index in check.servers.indices where check.servers[index].accountId == account && check.servers[index].name == name { check.servers[index].state = .connected }
      desk.connections = check
    case .github, .needs: break
    }
  }
}
#endif
