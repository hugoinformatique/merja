import MerjaKit
import SwiftUI

/// Une session : la conversation, et le terminal de l'autre côté.
struct SessionView: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  var id: String
  /// Ouvert côté terminal pour une demande : le choix retenu ne change pas.
  @State private var forced = false
  @State private var isRenaming = false
  @State private var isClosing = false
  @State private var isMoving = false
  @State private var isTuning = false
  @State private var name = ""
  @State private var visit: SiteVisit?
  @State private var hands: HandsFree?
  @State private var rewinding: Rewinding?

  /// Le retour en arrière, ouvert sur la liste ou sur une demande.
  private struct Rewinding: Identifiable {
    var point: String?
    var id: String { point ?? "" }
  }

  var body: some View {
    Group {
      if let session = store.session(id) {
        ZStack {
          if session.state == .interrupted { Interrupted(session: session) } else if !showsTerminal(session) {
            ChatView(session: session, openTerminal: { flip(session) }, talk: { talk(session) }, rewind: { rewinding = Rewinding(point: $0) }).transition(.move(edge: .leading).combined(with: .opacity))
          } else {
            TerminalScreen(session: session).transition(.move(edge: .trailing).combined(with: .opacity))
          }
        }
        .toolbar { toolbar(session) }
        .fullScreenCover(item: $hands) { HandsFreeView(hands: $0).environment(store).environment(model).tint(Ink.accent) }
        .navigationTitle(session.name)
        .navigationSubtitle(subtitle(session))
        .alert(tr("Renommer la session"), isPresented: $isRenaming) {
          TextField(tr("Nom"), text: $name)
          Button(tr("Annuler"), role: .cancel) {}
          Button(tr("Renommer")) { rename(to: name) }
          if store.can("sessions.title") { Button(tr("Titre automatique")) { rename(to: nil) } }
        }
        .confirmationDialog(tr("Terminer cette session ?"), isPresented: $isClosing, titleVisibility: .visible) {
          ClosingChoices(session: session) { copy in
            Task { if await model.attempt({ try await store.close(session, withCopy: copy) }) != nil { dismiss() } }
          }
        } message: { ClosingChoices.message(session) }
        .sheet(item: $rewinding) { PointsSheet(session: session, first: $0.point).environment(store).environment(model).tint(Ink.accent) }
        .sheet(isPresented: $isMoving) { AccountSheet(session: session).environment(store).environment(model) }
        .sheet(isPresented: $isTuning) { EffortSheet(session: session).environment(store).environment(model).tint(Ink.accent) }
      } else {
        FailureView(failure: Failure("session_not_found")).padding().frame(maxHeight: .infinity, alignment: .top)
      }
    }
    .background(Ink.page)
    .toolbarTitleDisplayMode(.inline)
    .toolbarVisibility(.hidden, for: .tabBar)
    .task { await store.followSites() }
    .onChange(of: model.terminalWanted, initial: true) {
      guard model.terminalWanted == id else { return }
      model.terminalWanted = nil
      (forced, hands) = (true, nil)
    }
    .fullScreenCover(item: $visit) { SiteView(visit: $0) }
  }

  private func subtitle(_ session: Session) -> String {
    let line = store.line(id)
    if session.resumesAlone { return Session.resuming }
    return switch session.mood {
    case .working: line?.step?.sentence ?? tr("Au travail")
    case .asking: tr("Vous attend")
    case .limited: tr("Limite du compte atteinte")
    default: Format.joined([store.place(of: session), session.toolAndAccount(store.assistants, store.accounts)])
    }
  }

  private func showsTerminal(_ session: Session) -> Bool { forced || store.showsTerminal(session) }

  private func flip(_ session: Session) {
    let terminal = !showsTerminal(session)
    withAnimation(.snappy) {
      forced = false
      store.choose(id, terminal: terminal)
    }
  }

  private func rename(to name: String?) {
    Task { await model.attempt { _ = try await store.api.rename(id, to: name); await store.read(.sessions) } }
  }

  /// Le bouton dès qu'un agent tourne : grisé, avec sa raison, quand sa conversation ne se lit pas.
  @ViewBuilder private func pane(_ session: Session) -> some View {
    if case .blocked(let access) = store.conversing(session) {
      Menu {
        Button {} label: {
          Text(tr("Conversation"))
          if let why = access.why { Text(why) }
        }
        .disabled(true)
      } label: { Label(tr("Conversation"), systemImage: "bubble.left.and.text.bubble.right").foregroundStyle(Ink.soft) }
    } else {
      let terminal = showsTerminal(session)
      Button(terminal ? tr("Conversation") : tr("Terminal"), systemImage: terminal ? "bubble.left.and.text.bubble.right" : "terminal") { flip(session) }
        .contentTransition(.symbolEffect(.replace))
    }
  }

  private func talk(_ session: Session) { hands = HandsFree(session, store: store) }

  @ToolbarContentBuilder private func toolbar(_ session: Session) -> some ToolbarContent {
    if let site = store.sites(of: session).first, site.page {
      ToolbarItem(placement: .topBarTrailing) {
        Button(tr("Voir l’app"), systemImage: "macwindow") { visit = SiteVisit(site, session: store.conversing(session) == .open ? session : nil, store: store) }
      }
    }
    if store.conversing(session) != .never, session.state != .interrupted {
      ToolbarItem(placement: .topBarTrailing) { pane(session) }
    }
    ToolbarItem(placement: .topBarTrailing) {
      Menu {
        // Pendant que l'agent travaille, le bouton du champ sert à l'arrêter : les mains libres restent ici.
        if store.conversing(session) == .open, session.state != .interrupted { Button(tr("Mains libres"), systemImage: "waveform") { talk(session) } }
        if session.kind.talks { Button(tr("Changer de compte"), systemImage: "person.crop.circle") { isMoving = true } }
        if Carryover.offered(session, capable: store.can("sessions.recap")) {
          Button(Carryover.offer, systemImage: "arrow.turn.up.right") { model.sheet = .carry(session.id) }
        }
        if store.can("sessions.effort"), let level = session.effort, session.state != .interrupted {
          Button { isTuning = true } label: {
            Text(Effort.title)
            Text(Effort.name(level))
            Image(systemName: "gauge.with.dots.needle.50percent")
          }
        }
        if store.can("projects.commit"), let project = store.project(of: session), project.git != nil {
          Button(tr("Relire et enregistrer"), systemImage: "checklist") {
            model.paths[model.tab, default: []].append(.review(project: project.id, folder: session.projectPath == nil ? nil : session.cwd, session: store.conversing(session) == .open ? id : nil))
          }
        }
        if session.kind == .claude || session.kind == .codex, store.can("sessions.points") {
          Button(tr("Retour en arrière"), systemImage: "arrow.uturn.backward") { rewinding = Rewinding() }
        }
        Button(tr("Renommer"), systemImage: "pencil") { (name, isRenaming) = (session.name, true) }
        Button(tr("Nouvelle session ici"), systemImage: "plus") { model.sheet = .newSession(folder: session.cwd, draft: "") } // fr : « plus » est un nom de symbole
        if let conversation = session.conversationId { Button(tr("Copier l’identifiant"), systemImage: "doc.on.doc") { UIPasteboard.general.string = conversation } }
        Divider()
        Button(tr("Terminer la session"), systemImage: "xmark", role: .destructive) { isClosing = true }.tint(.red)
      } label: { Label(tr("Plus"), systemImage: "ellipsis") }
    }
  }
}

private struct Interrupted: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  var session: Session
  @State private var isOpening = false

  var body: some View {
    VStack(spacing: 0) {
      if store.conversing(session) == .open { ChatThread(conversation: store.conversation(session.id), session: session, tail: AnyView(EmptyView())) } else { Spacer() }
      VStack(alignment: .leading, spacing: 12) {
        Text(tr("Session interrompue")).font(.headline)
        Text(tr("Le serveur a redémarré, ou l’outil s’est arrêté. Rouvrez-la pour reprendre où elle en était.")).font(.subheadline).foregroundStyle(Ink.soft)
        if store.can("sessions.effort"), session.assistant == "vibe" { Text(Effort.reopened).font(.subheadline).foregroundStyle(Ink.soft) }
        Button {
          Task {
            isOpening = true
            await model.attempt { _ = try await store.api.reopen(session.id); await store.read(.sessions) }
            isOpening = false
          }
        } label: { if isOpening { ProgressView().frame(maxWidth: .infinity) } else { Text(tr("Rouvrir")).frame(maxWidth: .infinity) } }
          .prominent().controlSize(.large).disabled(isOpening)
      }
      .padding(18).card(28).padding(16)
    }
    .task {
      let conversation = store.conversation(session.id)
      if store.conversing(session) == .open { await conversation.watch() }
    }
  }
}

/// Poursuivre avec un autre compte, le mieux placé d'abord.
struct AccountSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  var session: Session
  @State private var moving: String?

  var body: some View {
    let tool: ToolId = session.kind == .codex ? .codex : .claude
    let current = store.account(of: session)
    let ranked = store.ranked(tool).filter { $0.accountId != current?.id }
    let advised = ranked.first
    NavigationStack {
      List {
        if let current {
          Section { AccountRow(account: current, windows: store.windows(of: current), note: tr("Compte de cette session")).rowCard() }
        }
        Section {
          if ranked.isEmpty { Text(tr("Aucun autre compte \(tool.name) n’est connecté sur ce serveur. Ajoutez-en un dans les réglages, à la ligne Comptes.")).foregroundStyle(Ink.soft).rowCard() }
          ForEach(ranked, id: \.accountId) { advice in
            if let account = store.accounts?.accounts.first(where: { $0.id == advice.accountId }) {
              Button { move(to: account) } label: {
                HStack {
                  AccountRow(account: account, windows: store.windows(of: account), note: advice == advised && advice.informed ? tr("Conseillé. \(advice.words())") : advice.words())
                  if moving == account.id { ProgressView() }
                }
              }
              .buttonStyle(.plain).disabled(moving != nil).rowCard()
            }
          }
        } header: { SectionTitle(tr("Continuer avec")) } footer: { Note(tr("La conversation est recopiée dans l’autre compte. L’original reste en place.")) }
      }
      .page()
      .navigationTitle(tr("Changer de compte")).toolbarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { dismiss() } } }
    }
    .presentationDetents([.medium, .large])
    .task { await store.read(.accounts); await store.read(.usage) }
    .task(id: store.can("usage.limits")) { await store.askLimits() }
  }

  private func move(to account: Account) {
    Task {
      moving = account.id
      let moved = await model.attempt { try await store.api.move(session.id, to: account.id) }
      await store.read(.sessions)
      moving = nil
      if moved != nil {
        Haptics.drop()
        dismiss()
      }
    }
  }
}

/// Un compte : ce qu'il reste sur 5 heures et sur 7 jours, et quand chaque fenêtre se renouvelle.
struct AccountRow: View {
  var account: Account
  var windows: [Advisor.Window]
  var note: String

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(account.shownName).font(.body.weight(.semibold))
      Text(note).font(.subheadline).foregroundStyle(Ink.soft)
      ForEach([Advisor.fiveHours, Advisor.sevenDays], id: \.self) { minutes in
        line(minutes == Advisor.fiveHours ? "5 h" : "7 j", windows.first { $0.minutes == minutes })
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(.rect)
    .accessibilityElement(children: .combine)
  }

  private func line(_ name: String, _ window: Advisor.Window?) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack(spacing: 6) {
        Text(name).foregroundStyle(Ink.soft)
        if let window {
          Capsule().fill(Ink.sunken).overlay(alignment: .leading) { GeometryReader { box in Capsule().fill(window.rest < 10 ? Ink.danger : Ink.water).frame(width: box.size.width * window.rest / 100) } }
            .frame(width: 54, height: 6)
        }
        Text(window.map { tr("reste \(Format.percent($0.rest))") } ?? tr("reste inconnu")).monospacedDigit()
      }
      if let window { Text(Format.opening(Advisor.renewal(resetsAtMs: window.resetsAtMs, renewed: window.renewed))).foregroundStyle(Ink.soft) }
    }
    .font(.caption)
  }
}
