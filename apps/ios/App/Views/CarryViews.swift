import MerjaKit
import SwiftUI

/// La reprise, rappelée juste au-dessus du champ, dans le langage des attentes.
struct CarryLine: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  var conversation: Conversation
  var session: Session

  var body: some View {
    if let line = Carryover.line(conversation.recap, queued: session.queued) {
      let isWriting = conversation.recap?.state == .writing
      HStack(spacing: 10) {
        Text(line).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        Button {
          Haptics.tick()
          if isWriting { Task { await model.attempt { try await conversation.forgetRecap(); await store.read(.sessions) } } } else { model.sheet = .carry(session.id) }
        } label: {
          Text(isWriting ? tr("Annuler") : conversation.recap?.state == .failed ? tr("Voir") : tr("Relire")).font(.footnote.weight(.semibold)).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
      }
      .padding(.horizontal, 18).padding(.vertical, 6)
      .glassEffect(.regular, in: .rect(cornerRadius: 24))
      .transition(.move(edge: .bottom).combined(with: .opacity))
    }
    if session.limited, conversation.recap == nil, Carryover.offered(session, capable: store.can("sessions.recap")) {
      Button { model.sheet = .carry(session.id) } label: {
        Text(Carryover.offer).font(.footnote.weight(.semibold)).frame(minHeight: 32)
      }
      .buttonStyle(.glass)
    }
  }
}

/// Une conversation longue : ce qu'elle coûte, et les trois façons d'en sortir.
struct LongNotice: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  var conversation: Conversation
  var session: Session
  @State private var isOpen = false
  @State private var wantsCarry = false

  var body: some View {
    if session.kind.talks, conversation.recap == nil, let long = LongTalk(store.weight(of: session.id), settled: conversation.settled, nowMs: Format.ms(.now)) {
      Button { isOpen = true } label: { Text(long.pill).font(.footnote.weight(.semibold)).monospacedDigit().frame(minHeight: 32) }
        .buttonStyle(.glass)
        // La seconde feuille n'attend pas que la première soit partie : elle s'ouvre après.
        .sheet(isPresented: $isOpen, onDismiss: carryOn) { choices(long) }
    }
  }

  private func carryOn() {
    guard wantsCarry else { return }
    wantsCarry = false
    model.sheet = .carry(session.id)
  }

  private func choices(_ long: LongTalk) -> some View {
    let isBusy = conversation.chat?.busy == true || conversation.chat?.requests.isEmpty == false
    return NavigationStack {
      List {
        Section {
          Text(long.explanation).foregroundStyle(Ink.soft).rowCard()
        }
        Section {
          if Carryover.offered(session, capable: store.can("sessions.recap")) {
            row(Carryover.offer, Carryover.offerBody) {
              wantsCarry = true
              isOpen = false
            }
          }
          ForEach(LongTalk.Command.allCases, id: \.self) { command in
            row(command.title, command.body) { send(command, long.tokens) }.disabled(isBusy)
          }
        } footer: { if isBusy { Note(LongTalk.busy) } }
      }
      .page()
      .navigationTitle(LongTalk.title).toolbarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { isOpen = false } } }
    }
    .presentationDetents([.medium, .large])
  }

  private func row(_ title: String, _ detail: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.body.weight(.semibold))
        Text(detail).font(.subheadline).foregroundStyle(Ink.soft)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .rowCard()
  }

  private func send(_ command: LongTalk.Command, _ tokens: Int) {
    isOpen = false
    Haptics.drop()
    Task { if await model.attempt({ try await conversation.command(command) }) != nil { conversation.settled = tokens } }
  }
}

/// Relire la reprise, choisir qui la reçoit, ouvrir la session.
struct CarrySheet: View {
  @Environment(ServerStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  var session: String

  var body: some View {
    NavigationStack {
      Group {
        if let origin = store.session(session) { CarryForm(origin: origin) } else { FailureView(failure: Failure("session_not_found")).padding() }
      }
      .navigationTitle(Carryover.review).toolbarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { dismiss() } } }
    }
  }
}

private struct CarryForm: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  var origin: Session
  @State private var tool: String
  /// Le compte touché. Sans lui, celui de la session.
  @State private var picked: String?
  @State private var pick: LaunchPick
  @State private var text = ""
  @State private var isLoaded = false
  @State private var isAsking = false
  @State private var isOpening = false
  @State private var failure: Failure?

  init(origin: Session) {
    self.origin = origin
    _tool = State(initialValue: Carryover.target(of: origin))
    _pick = State(initialValue: LaunchPick(model: origin.model, touched: origin.effort))
  }

  private var conversation: Conversation { store.conversation(origin.id) }
  /// L'état à jour : il dit si la demande attend encore.
  private var current: Session { store.session(origin.id) ?? origin }
  private var stage: Carryover.Stage { Carryover.stage(conversation.recap, queued: current.queued) }
  private var targets: [Carryover.Target] { Carryover.targets(of: origin, tools: store.tools, assistants: store.assistants, chatAssistants: store.can("chat.assistants")) }
  private var target: Carryover.Target { targets.first { $0.id == tool } ?? targets[0] }
  private var originAccount: String? { store.account(of: origin)?.id }
  private var account: String? {
    guard let owner = target.account else { return nil }
    let own = tool == Carryover.target(of: origin) ? originAccount : nil
    return Advisor.selection(picked: picked ?? own, advised: store.advice(for: owner)?.accountId, among: accounts(owner))
  }
  private var launch: LaunchRequest {
    pick.request(kind: target.kind, assistant: target.assistant, account: account, folder: origin.cwd, text: text)
  }

  /// À part du corps : le compilateur n’a pas à tout typer d’un seul tenant.
  private var form: some View {
    Form {
      if let failure {
        Section { FailureView(failure: failure) }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
      }
      switch stage {
      case .idle:
        Section {
          if isAsking || failure == nil { ProgressView().frame(maxWidth: .infinity) } else { Button(tr("Réessayer")) { ask(nil) } }
        }
        .listRowBackground(Ink.card)
        if failure != nil { withoutAgent }
      case .writing(let line):
        Section {
          HStack(spacing: 12) {
            ProgressView()
            Text(line)
          }
          Button(tr("Annuler"), role: .cancel) { cancel() }
        } footer: { Note(tr("Vous pouvez quitter cet écran.")) }
          .listRowBackground(Ink.card)
      case .failed:
        Section {
          Text(Carryover.failed).font(.headline)
          Button(tr("Réessayer")) { ask(nil) }.disabled(isAsking)
        }
        .listRowBackground(Ink.card)
        withoutAgent
      case .review: review
      }
    }
  }

  var body: some View {
    form
    .page()
    .safeAreaBar(edge: .bottom) {
      if stage == .review {
        Button { open() } label: { if isOpening { ProgressView().frame(maxWidth: .infinity) } else { Text(Carryover.open).frame(maxWidth: .infinity) } }
          .prominent().controlSize(.large).disabled(isOpening || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          .padding(.horizontal, 16).padding(.vertical, 8)
      }
    }
    .interactiveDismissDisabled(isOpening)
    .readsLaunch(stage == .review ? launch : nil, into: $pick, store: store)
    .onChange(of: tool) {
      picked = nil
      pick = tool == Carryover.target(of: origin) ? LaunchPick(model: origin.model, touched: origin.effort) : LaunchPick()
    }
    .onChange(of: conversation.recap, initial: true) { load() }
    .onChange(of: text) {
      if isLoaded, let recap = conversation.recap, recap.state == .ready { conversation.savedRecap = Carryover.saved(text, of: recap) }
    }
    .task { await start() }
    .task(id: conversation.recap?.state == .writing) {
      while conversation.recap?.state == .writing, !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(1500))
        await conversation.readRecap(capable: true, flagged: true)
      }
    }
    .task {
      async let tools: Void = store.read(.tools)
      async let assistants: Void = store.read(.assistants)
      async let accounts: Void = store.read(.accounts)
      async let usage: Void = store.read(.usage)
      _ = await (tools, assistants, accounts, usage)
    }
  }

  private var withoutAgent: some View {
    Section { Button(tr("Préparer sans l’agent")) { ask(.merja) }.disabled(isAsking) }.listRowBackground(Ink.card)
  }

  @ViewBuilder private var review: some View {
    Section {
      TextEditor(text: $text).frame(minHeight: 220).scrollContentBackground(.hidden).accessibilityLabel(tr("Reprise"))
    } header: {
      if conversation.recap?.source == .merja { Note(Carryover.prepared).textCase(nil) }
    } footer: { Note(Carryover.kept) }
      .listRowBackground(Ink.card)
    if let other = elsewhere { limit(other) }
    Section {
      Picker(tr("Outil"), selection: $tool) {
        ForEach(targets) { Text($0.name).tag($0.id) }
      }
    } footer: {
      VStack(alignment: .leading, spacing: 4) {
        Note(Carryover.folder(origin.cwd))
        if let sending { Text(sending).foregroundStyle(.primary) }
      }
    }
    .listRowBackground(Ink.card)
    EffortPicker(pick: $pick, tool: target.name)
    if let owner = target.account, accounts(owner).count > 1 { choice(owner) }
  }

  private var sending: String? {
    let same = tool == Carryover.target(of: origin)
    let name = store.accounts?.accounts.first { $0.id == account }?.shownName
    return Carryover.sending(tool: target.name, sameTool: same, account: name, sameAccount: account == originAccount)
  }

  private func accounts(_ tool: ToolId) -> [Account] { (store.accounts?.accounts ?? []).filter { $0.tool == tool && $0.login != .loggedOut } }

  /// À la limite, un autre compte ou outil, tant qu'aucun autre n'est choisi.
  private var elsewhere: (tool: String, account: String)? {
    guard current.limited, tool == Carryover.target(of: origin), account == originAccount else { return nil }
    let ranked = targets.compactMap(\.account).flatMap { owner in store.ranked(owner).map { (tool: owner.rawValue, advice: $0) } }
    return Carryover.elsewhere(ranked, tool: tool, account: originAccount)
  }

  @ViewBuilder private func limit(_ other: (tool: String, account: String)) -> some View {
    if let found = store.accounts?.accounts.first(where: { $0.id == other.account }) {
      let name = Format.joined([found.tool.name, found.shownName])
      Section {
        Text(tr("Limite du compte atteinte")).foregroundStyle(Ink.danger)
        Button(tr("Continuer avec \(name)")) {
          Haptics.tick()
          if tool == other.tool { picked = other.account } else {
            tool = other.tool
            // Le changement d'outil oublie le compte : le reposer après.
            Task { picked = other.account }
          }
        }
      }
      .listRowBackground(Ink.card)
    }
  }

  private func choice(_ owner: ToolId) -> some View {
    let chosen = account
    return Section {
      ForEach(store.ranked(owner), id: \.accountId) { advice in
        if let found = store.accounts?.accounts.first(where: { $0.id == advice.accountId }) {
          Button {
            Haptics.tick()
            picked = found.id
          } label: {
            HStack(spacing: 12) {
              AccountRow(account: found, windows: store.windows(of: found), note: advice.words())
              Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Ink.accent).opacity(found.id == chosen ? 1 : 0).accessibilityHidden(true)
            }
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(found.id == chosen ? .isSelected : [])
        }
      }
    } header: { SectionTitle(tr("Compte")) }
      .listRowBackground(Ink.card)
  }

  private func load() {
    guard !isLoaded, let recap = conversation.recap, recap.state == .ready else { return }
    text = Carryover.text(of: recap, saved: conversation.savedRecap)
    isLoaded = true
  }

  /// Ouvert par la proposition : la reprise se demande d'elle-même. Déjà là, elle se montre.
  private func start() async {
    do {
      await conversation.readRecap(capable: true, flagged: true)
      if conversation.recap == nil { try await conversation.askRecap(nil) }
      await store.read(.sessions)
    } catch { failure = error as? Failure ?? .offline }
  }

  private func ask(_ source: RecapSource?) {
    Task {
      (isAsking, failure, isLoaded) = (true, nil, false)
      defer { isAsking = false }
      do {
        try await conversation.askRecap(source)
        await store.read(.sessions)
      } catch {
        Haptics.failure()
        failure = error as? Failure ?? .offline
      }
    }
  }

  private func cancel() {
    Task {
      do {
        try await conversation.forgetRecap()
        await store.read(.sessions)
        dismiss()
      } catch { failure = error as? Failure ?? .offline }
    }
  }

  private func open() {
    Task {
      (isOpening, failure) = (true, nil)
      defer { isOpening = false }
      let request = Carryover.request(
        from: origin, to: target, account: account, model: launch.model, effort: pick.effort(for: launch), text: text)
      do {
        let made = try await store.create(request, message: "")
        Haptics.drop()
        dismiss()
        conversation.carried()
        model.show(session: made.id)
      } catch {
        // Le texte reste à l'écran, et sur l'appareil.
        Haptics.failure()
        withAnimation(.snappy) { failure = error as? Failure ?? .offline }
      }
    }
  }
}

/// La demande porte sur autre chose : une carte, à la place d'une question. Texte écrit par une IA, montré tel quel.
struct TopicCard: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  var conversation: Conversation
  var topic: SessionTopic
  @State private var isWhole = false
  @State private var sending: TopicAction?
  @State private var failure: Failure?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(SessionTopic.heading).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
      Text(verbatim: topic.title).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
      Text(verbatim: topic.request).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(isWhole ? nil : 3)
      if topic.isLong, !isWhole { Button(tr("Tout afficher")) { withAnimation(.snappy) { isWhole = true } }.font(.footnote.weight(.semibold)).frame(minHeight: 44) }
      if let failure {
        Text(failure.what).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.danger)
        Text(failure.fix).font(.footnote).foregroundStyle(Ink.soft)
      }
      Button { decide(.open) } label: { label(tr("Ouvrir une nouvelle session"), .open) }.prominent()
      Button { decide(.close) } label: { label(tr("Copier"), .close) }.buttonStyle(.bordered)
      Button { decide(.stay) } label: { label(tr("Continuer ici"), .stay) }.buttonStyle(.bordered)
    }
    .controlSize(.large)
    .disabled(sending != nil)
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .card(28)
    .accessibilityElement(children: .contain)
  }

  private func label(_ title: String, _ action: TopicAction) -> some View {
    Group { if sending == action { ProgressView() } else { Text(title) } }.frame(maxWidth: .infinity)
  }

  private func decide(_ action: TopicAction) {
    // Copiée avant d'écrire au serveur : un échec ne la perd pas.
    if action == .close { UIPasteboard.general.string = topic.request }
    Haptics.tick()
    Task {
      (sending, failure) = (action, nil)
      defer { sending = nil }
      do {
        let done = try await conversation.decide(action)
        await store.read(.sessions)
        if let made = done.session {
          Haptics.drop()
          model.show(session: made.id)
        }
      } catch {
        Haptics.failure()
        failure = error as? Failure ?? .offline
      }
    }
  }
}

/// En tête du fil : d'où vient cette session, et où elle continue. Une session fermée n'a plus de lien.
struct CarryLinks: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  var session: Session

  var body: some View {
    let all = store.sessions ?? []
    if let link = Carryover.origin(of: session, in: all) { line(link) }
    if let link = Carryover.followUp(of: session, in: all) { line(link) }
  }

  private func line(_ link: (words: String, id: String)) -> some View {
    Button { model.show(session: link.id) } label: {
      Text(link.words).font(.footnote).foregroundStyle(Ink.soft).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
    }
    .buttonStyle(.plain)
  }
}
