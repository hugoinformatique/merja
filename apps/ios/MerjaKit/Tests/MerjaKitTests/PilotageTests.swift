import Foundation
import Testing
@testable import MerjaKit

private let now = 1_800_000_000_000
private let utc = TimeZone(identifier: "UTC")!

private func candidate(_ id: String, five: Double?, week: Double?, fiveIn: Int = 200, main: Bool = false) -> Advisor.Candidate {
  let limits = [(300, five, fiveIn), (10_080, week, 6000)].compactMap { minutes, used, left in
    used.map { RateLimit(resetsAtMs: now + left * 60_000, usedPercent: $0, windowMinutes: minutes) }
  }
  let usage = AccountUsage(accountId: id, daily: [], rateLimits: RateLimits(limits: limits, observedAtMs: now, source: .statusline), tool: .claude)
  return .init(account: account(id, main: main), usage: usage)
}

private func account(_ id: String, main: Bool = false, tool: ToolId = .claude) -> Account {
  Account(configDir: "/h/\(id)", default: main, id: id, label: id, login: .loggedIn, tool: tool)
}

private func session(_ kind: SessionKind, assistant: String? = nil, agent: ChatAccess? = nil, accountId: String? = nil, left: Bool = false) -> Session {
  var session = Session(cols: 80, createdAtMs: 1, cwd: "/a", id: "s", kind: kind, name: "n", rows: 24, state: .running, viewers: 0)
  session.assistant = assistant
  session.toolLeft = left
  session.agent = agent.map { LiveAgent(accountId: accountId, chat: $0, name: "Claude Code", tool: "claude") }
  return session
}

@Suite struct AccountChoiceTests {
  func words(_ advice: Advisor.Advice) -> String { advice.words(now: Format.date(ms: now), zone: utc) }

  @Test func nothingIsLeftToBeLost() throws {
    let advice = try #require(Advisor.advise([candidate("a", five: 30, week: 20, fiveIn: 50), candidate("b", five: 0, week: 20, fiveIn: 240)], nowMs: now))
    #expect(advice.accountId == "a")
    #expect(words(advice) == "70\u{a0}% seraient perdus dans 50 min")
  }

  @Test func anEmptyWeekOutweighsTheHurry() throws {
    let advice = try #require(Advisor.advise([candidate("a", five: 30, week: 97, fiveIn: 50), candidate("b", five: 0, week: 20, fiveIn: 240)], nowMs: now))
    #expect(advice.accountId == "b")
  }

  @Test func aFullAccountComesLastWithItsReturn() throws {
    let ranked = Advisor.rank([candidate("a", five: 100, week: 5, fiveIn: 90), candidate("b", five: 80, week: 20)], nowMs: now)
    #expect(ranked.map(\.accountId) == ["b", "a"])
    #expect(words(ranked[1]) == "À sa limite, de retour \(Format.when(ms: now + 90 * 60_000, now: Format.date(ms: now), zone: utc))")
  }

  @Test func aChoiceAlreadyMadeStays() {
    let accounts = [account("main", main: true), account("other")]
    #expect(Advisor.selection(picked: nil, advised: nil, among: accounts) == "main")
    #expect(Advisor.selection(picked: nil, advised: "other", among: accounts) == "other")
    #expect(Advisor.selection(picked: "main", advised: "other", among: accounts) == "main")
    // Un compte d'un autre outil, choisi avant d'en changer, ne compte plus.
    #expect(Advisor.selection(picked: "codex", advised: "other", among: accounts) == "other")
  }

  @Test func anUnknownWindowIsSaidUnknown() {
    let day = Format.date(ms: now)
    #expect(Advisor.renewal(resetsAtMs: nil, renewed: false, now: day, zone: utc) == "renouvellement inconnu")
    #expect(Advisor.renewal(resetsAtMs: nil, renewed: true, now: day, zone: utc) == "vient de se renouveler")
    #expect(Advisor.renewal(resetsAtMs: now, renewed: false, now: day, zone: utc).hasPrefix("se renouvelle à "))
  }

  @Test func delays() {
    #expect(Format.delay(ms: 50 * 60_000) == "50 min")
    #expect(Format.delay(ms: 245 * 60_000) == "4 h 05")
    #expect(Format.delay(ms: (51 * 60) * 60_000) == "2 j 3 h")
  }

  @Test func theOriginalAccountIsNeverForgotten() {
    #expect(!account("main", main: true).canForget && account("other").canForget)
  }
}

@Suite struct PaneTests {
  @Test func decidesWhoHasAConversation() {
    #expect(session(.claude).conversing(assistants: false) == .open)
    #expect(session(.codex, left: true).conversing(assistants: false) == .open)
    #expect(session(.shell).conversing(assistants: true) == .never)
    #expect(session(.shell, agent: .available).conversing(assistants: true) == .open)
    for access in [ChatAccess.pending, .ambiguous, .unsupported, .unknown] {
      #expect(session(.shell, agent: access).conversing(assistants: true) == .blocked(access))
      #expect(access.why != nil)
    }
    #expect(session(.assistant, assistant: "vibe").conversing(assistants: true) == .open)
    #expect(session(.assistant, assistant: "gemini", left: true).conversing(assistants: true) == .open)
    #expect(session(.assistant, assistant: "vibe").conversing(assistants: false) == .never)
    #expect(session(.assistant, assistant: "aider").conversing(assistants: true) == .never)
    #expect(session(.assistant, assistant: "aider", agent: .unsupported).conversing(assistants: true) == .blocked(.unsupported))
    #expect(session(.unknown).conversing(assistants: true) == .never)
  }

  @Test func aTerminalStaysOneUntilAsked() {
    let shell = session(.shell, agent: .available)
    #expect(shell.showsTerminal(chosen: nil, assistants: true))
    #expect(!shell.showsTerminal(chosen: false, assistants: true))
    // L'agent quitté, le terminal revient quoi qu'on ait choisi.
    #expect(session(.shell).showsTerminal(chosen: false, assistants: true))
    #expect(!session(.claude).showsTerminal(chosen: nil, assistants: true))
    #expect(session(.claude).showsTerminal(chosen: true, assistants: true))
    #expect(session(.shell, agent: .pending).showsTerminal(chosen: false, assistants: true))
  }

  @Test func keepsTheLatestChoicesOnly() {
    var choices = PaneChoices()
    for index in 0...PaneChoices.most { choices["s\(index)"] = index % 2 == 0 }
    #expect(choices["s0"] == nil)
    #expect(choices["s1"] == false)
    choices["s1"] = true
    choices["neuve"] = false
    // Rechoisie, elle redevient la plus récente.
    #expect(choices["s1"] == true && choices["s2"] == nil)
    #expect(PaneChoices(saved: choices.saved) == choices)
    #expect(PaneChoices(saved: Data("x".utf8)) == PaneChoices())
  }

  @Test func namesTheAgentAndItsAccount() {
    let accounts = Accounts(accounts: [account("claude", main: true), account("atelier")], detected: [])
    let visitor = session(.shell, agent: .available, accountId: "atelier")
    #expect(visitor.toolName == "Claude Code")
    #expect(visitor.toolAndAccount(nil, accounts) == "Claude Code, atelier")
    #expect(accounts.account(of: visitor)?.id == "atelier")
    // Un compte que Merja ne connaît pas reste inconnu : jamais celui par défaut.
    #expect(accounts.account(of: session(.shell, agent: .available)) == nil)
    #expect(accounts.account(of: session(.claude))?.id == "claude")
    #expect(session(.claude).toolAndAccount(nil, accounts) == "Claude Code")
    #expect(session(.shell).toolName == "Terminal")
    #expect(session(.claude).visitor == nil && session(.claude, agent: .available).visitor == nil)
    // L'outil de la session quitté, celui qu'on y lance à la main n'est pas le sien.
    #expect(session(.claude, agent: .available, left: true).visitor != nil)
    #expect(session(.assistant, assistant: "crush", agent: .available, left: true).conversing(assistants: true) == .open)
  }
}

@Suite struct AttachedTests {
  let id = String(repeating: "0f", count: 16)

  @Test func onlyPreparesRealImages() {
    #expect(Attached.isImage("Photo.JPG") && Attached.isImage("a.b.heic"))
    #expect(!Attached.isImage("logo.svg") && !Attached.isImage("png") && !Attached.isImage("rapport.pdf"))
  }

  @Test func refusesTooMuch() {
    #expect(throws: Failure("file_too_large")) { try Attached.check(size: Attached.largest + 1, already: 0) }
    #expect(throws: Failure("too_many_files")) { try Attached.check(size: 1, already: 10) }
    #expect(throws: Never.self) { try Attached.check(size: Attached.largest, already: 9) }
    #expect(throws: Never.self) { try Attached.check(size: nil, already: 0) }
  }

  @Test func showsSentPathsAsNames() {
    let path = "/home/x/.local/state/merja/files/s1/\(id)/Devis été.pdf"
    #expect(Attached.sent("Lis ceci\n\(path)") == (text: "Lis ceci", files: [.init(name: "Devis été.pdf")]))
    #expect(Attached.sent("Fichiers joints :\n\(path)\n\(path)") == (text: "", files: [.init(name: "Devis été.pdf"), .init(name: "Devis été.pdf")]))
    // Au milieu du message, ou sans la forme exacte, un chemin reste du texte.
    for text in ["\(path)\nmerci", "/home/x/files/s1/abc/a.pdf", "src/files/s1/\(id)/a.pdf", "Fichier joint :"] {
      #expect(Attached.sent(text) == (text: text, files: []))
    }
  }

  private func path(_ name: String, folder: String = "0f") -> String {
    "/home/x/.local/state/merja/files/s1/\(String(repeating: folder, count: 16))/\(name)"
  }

  @Test func showsOnlyTheOriginalNextToItsText() {
    let one = Attached.sent("Lis\n\(path("facture.pdf.md"))\n\(path("facture.pdf"))")
    #expect(one == (text: "Lis", files: [.init(name: "facture.pdf", extracted: true)]))
    let told = Attached.sent("Lis\n\(path("facture.pdf.md"))\n\(path("facture.pdf")) (original, seulement si le texte ne suffit pas)")
    #expect(told.text == "Lis" && told.files == [.init(name: "facture.pdf", extracted: true)])
    let bare = Attached.sent("Fichiers joints :\n\(path("facture.md"))\n\(path("facture"))")
    #expect(bare == (text: "", files: [.init(name: "facture", extracted: true)]))
  }

  @Test func hidesWhatTheToolIsToldAboutAScan() {
    let sent = Attached.sent("Fichier joint :\n\(path("scan.pdf")) (aucun texte à extraire, à ouvrir tel quel)")
    #expect(sent == (text: "", files: [.init(name: "scan.pdf")]))
  }

  @Test func readsWhatAnEnglishAgentWrote() {
    #expect(Attached.sent("Attached files:\n\(path("a.pdf.md"))\n\(path("a.pdf")) (original, only if the text is not enough)") == (text: "", files: [.init(name: "a.pdf", extracted: true)]))
    #expect(Attached.sent("Attached file:\n\(path("scan.pdf")) (no text to extract, open it as is)") == (text: "", files: [.init(name: "scan.pdf")]))
  }

  @Test func leavesALoneFileAsItIs() {
    #expect(Attached.sent(path("facture.pdf")).files == [.init(name: "facture.pdf")])
    #expect(Attached.sent(path("facture.pdf.md")).files == [.init(name: "facture.pdf.md")])
  }

  @Test func keepsTheUsersOwnMarkdownFromAnotherFolder() {
    let message = "\(path("facture.pdf.md", folder: "0b"))\n\(path("facture.pdf"))"
    #expect(Attached.sent(message).files == [.init(name: "facture.pdf.md"), .init(name: "facture.pdf")])
  }

  @Test func pairsEachFileAmongSeveral() {
    let message = [
      path("a.pdf.md"), path("a.pdf"), path("notes.md", folder: "0b"), path("b.pdf.md", folder: "0c"), path("b.pdf", folder: "0c"),
    ].joined(separator: "\n")
    #expect(Attached.sent(message).files == [.init(name: "a.pdf", extracted: true), .init(name: "notes.md"), .init(name: "b.pdf", extracted: true)])
  }
}

/// Garde les requêtes, répond ce qu'on lui dit.
private actor Recorder: Wire {
  private(set) var requests: [WireRequest] = []
  var answer = Data("{}".utf8)
  func reply(_ data: Data) { answer = data }
  func send(_ request: WireRequest) async throws -> Data {
    requests.append(request)
    return answer
  }
  func open(_ request: WireRequest) async throws -> any WireSocket { throw Failure("offline") }
}

@Suite struct PilotageWireTests {
  private func json(_ request: WireRequest) throws -> String {
    let object = try JSONSerialization.jsonObject(with: #require(request.body))
    return String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
  }

  @Test func anAutomaticTitleIsAWrittenNull() async throws {
    let wire = Recorder()
    _ = try? await MerjaAPI(wire).rename("s", to: nil)
    _ = try? await MerjaAPI(wire).rename("s", to: "Devis")
    let sent = await wire.requests
    #expect(try json(sent[0]) == #"{"name":null}"#)
    #expect(try json(sent[1]) == #"{"name":"Devis"}"#)
  }

  @Test func handlesAccounts() async throws {
    let wire = Recorder()
    let api = MerjaAPI(wire)
    try await api.add(account: DetectedAccount(configDir: "/h/.claude-perso", label: "perso", tool: .claude).adoption)
    try await api.rename(account: "a b", to: "Atelier")
    try await api.forget(account: "x")
    try await api.askLimits()
    let sent = await wire.requests
    #expect(sent.map { "\($0.method) \($0.path)" } == ["POST /v1/accounts", "PATCH /v1/accounts/a%20b", "DELETE /v1/accounts/x", "POST /v1/usage/limits"])
    #expect(try json(sent[0]) == #"{"config_dir":"/h/.claude-perso","label":"perso","tool":"claude"}"#)
    #expect(try json(sent[1]) == #"{"label":"Atelier"}"#)
    #expect(sent[2].body == nil && sent[3].body == nil)
  }

  @Test func sendsAFileRawAndItsNameAside() async throws {
    let wire = Recorder()
    await wire.reply(Data(#"{"id":"f1","name":"a.pdf","size":3}"#.utf8))
    let api = MerjaAPI(wire)
    let saved = try await api.add(file: Data("abc".utf8), named: "devis & été+1.pdf", to: "s")
    #expect(saved.id == "f1")
    try await api.say("s", "", files: ["f1"])
    _ = try? await api.enqueue("s", AddToQueue(files: ["f1"], text: "Lis"))
    let sent = await wire.requests
    #expect(sent[0].target == "/v1/sessions/s/files?name=devis%20%26%20%C3%A9t%C3%A9%2B1.pdf")
    #expect(sent[0].body == Data("abc".utf8) && sent[0].type == "application/octet-stream")
    #expect(try json(sent[1]) == #"{"files":["f1"],"images":[],"text":""}"#)
    #expect(try json(sent[2]).contains(#""files":["f1"]"#))
  }
}

private func terminalRequest(_ content: RequestContent) -> ChatRequest { ChatRequest(atMs: 0, content: content, id: "r", terminal: true) }

@Suite struct TerminalRequestTests {
  @Test func nothingToPickOffersNoReply() {
    let empty = LiveAskContent.approval(.init(action: .other, choices: [], partial: false, subject: "rm", tool: "Bash"))
    #expect(empty.hasNothingToPick)
    #expect(LiveAsk(atMs: 0, content: empty, others: 0, request: "r", session: "s").quickReplies.isEmpty)
    #expect(!LiveAskContent.question(.init(id: "q", options: ["a"], partial: false, text: "?")).hasNothingToPick)
  }

  @Test func theWristSendsATerminalQuestionToThePhone() async throws {
    let state = try await WristState.read(MerjaAPI(TerminalQuestion()), server: "x", guarded: false)
    let ask = try #require(state.sessions.first?.ask)
    #expect(ask.onPhone && ask.replies.isEmpty && ask.question == nil)
  }
}

/// Une question que le serveur met en avant, mais qui ne se règle que dans le terminal.
private actor TerminalQuestion: Wire {
  func send(_ request: WireRequest) async throws -> Data {
    let encoder = JSONEncoder()
    switch request.path {
    case "/v1/sessions":
      return try encoder.encode([Session(cols: 80, createdAtMs: 0, cwd: "/p", id: "s", kind: .claude, name: "n", rows: 24, state: .running, viewers: 0, waiting: true)])
    case "/v1/live":
      let content = LiveAskContent.question(.init(id: "q", options: ["a", "b"], partial: false, text: "Lequel ?"))
      return try encoder.encode(Live(ask: LiveAsk(atMs: 0, content: content, others: 0, request: "r", session: "s"), atMs: 0, lines: [], more: 0, server: "x", waiting: 1, working: 0))
    default:
      let question = ChatQuestion(freeText: false, id: "q", multiple: false, options: [QuestionOption(label: "a")], question: "Lequel ?", secret: false)
      return try encoder.encode(Chat(agents: [], busy: true, epoch: "e", full: true, hasEarlier: false, items: [], removed: [], requests: [terminalRequest(.questions(.init(questions: [question])))], revision: 1, state: .ready))
    }
  }
  func open(_ request: WireRequest) async throws -> any WireSocket { throw Failure("offline") }
}

@Suite struct PilotageDemoTests {
  let api = MerjaAPI(DemoServer(folder: Fixtures.folder, pace: .zero))

  @Test func accountsAreAddedRenamedAndForgotten() async throws {
    let found = try #require(await api.accounts().detected.first)
    try await api.add(account: found.adoption)
    var all = try await api.accounts()
    let added = try #require(all.accounts.first { $0.configDir == found.configDir })
    #expect(all.detected.isEmpty)
    try await api.rename(account: added.id, to: "Maison")
    #expect(try await api.accounts().accounts.contains { $0.id == added.id && $0.label == "Maison" })
    try await api.forget(account: added.id)
    all = try await api.accounts()
    #expect(!all.accounts.contains { $0.id == added.id } && all.detected.count == 1)
    await #expect(throws: Failure.self) { try await api.forget(account: "claude") }
  }

  @Test func anAgentStartedByHandAsksInItsTerminal() async throws {
    let visitor = try #require(await api.sessions().first { $0.visitor != nil })
    #expect(visitor.conversing(assistants: true) == .open)
    try await api.say(visitor.id, "Continue")
    var request: ChatRequest?
    for _ in 0..<50 where request == nil {
      request = try await api.chat(visitor.id).requests.first
      try await Task.sleep(for: .milliseconds(10))
    }
    let asked = try #require(request)
    #expect(asked.terminal && asked.content.choices.isEmpty)
    await #expect(throws: Failure("terminal_only")) { try await api.reply(visitor.id, request: asked.id, .dismiss) }
  }

  @Test func aSentFileShowsUpByItsName() async throws {
    let session = try #require(await api.sessions().first { $0.name == "Totaux de facture" })
    let saved = try await api.add(file: Data("abc".utf8), named: "devis.pdf", to: session.id)
    #expect(saved.id.count == 32 && saved.text == .extracted)
    try await api.say(session.id, "Lis", files: [saved.id])
    let said = try await api.chat(session.id).items.compactMap { if case .user(let said) = $0.content { said.text } else { nil } }
    #expect(said.contains { Attached.sent($0) == (text: "Lis", files: [.init(name: "devis.pdf", extracted: true)]) })
  }
}

extension RequestContent {
  fileprivate var choices: [ApprovalChoice] { if case .approval(let body) = self { body.choices } else { [] } }
}
