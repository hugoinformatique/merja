import MerjaKit
import SwiftUI

/// Confier une tâche : d'abord ce que l'on veut, puis à qui et où. Le compte est proposé avec sa raison.
struct NewSessionView: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State var folder: String?
  @State var message: String
  @AppStorage("lastTool") private var tool = "claude"
  /// Le compte touché. Sans lui, le compte conseillé est retenu.
  @State private var picked: String?
  @State private var wished = Place.here
  @State private var copy = ""
  /// Modèle et réflexion de l'IA.
  @State private var pick = LaunchPick()
  @State private var isStarting = false
  @State private var failure: Failure?
  @FocusState private var isWriting: Bool

  private var kind: SessionKind {
    switch tool { case "claude": .claude; case "codex": .codex; case "shell": .shell; default: .assistant }
  }
  private var talks: Bool { kind.talks }

  /// Dans le dossier du projet, dans une copie à elle, ou à la tête d'agents qui ont chacun la leur.
  private enum Place { case here, copy, team }
  /// Une copie part du dernier commit : sans commit, il n'y a rien à copier. Un agent plus ancien
  /// ignorerait ce choix et ouvrirait la session dans le dossier.
  private var places: [Place] {
    guard git?.head != nil else { return [.here] }
    return [.here] + (store.can("projects.copies") ? [.copy] : []) + (talks && store.can("team") ? [.team] : [])
  }
  private var place: Place { places.contains(wished) ? wished : .here }
  private var git: GitSummary? { store.projects?.first { $0.path == folder }?.git }

  var body: some View {
    NavigationStack {
      Form {
        if talks {
          Section {
            TextField(tr("Première demande"), text: $message, prompt: .hint(tr("Décrivez la tâche")), axis: .vertical).lineLimit(4...12).focused($isWriting)
              .accessibilityLabel(tr("Première demande"))
          } footer: { Note(tr("Vous pouvez aussi commencer sans rien demander.")) }
            .listRowBackground(Ink.card)
        }
        Section {
          Picker(tr("Outil"), selection: $tool) {
            ForEach(choices, id: \.id) { Text($0.name).tag($0.id) }
          }
          Picker(tr("Dossier"), selection: $folder) {
            Text(tr("Dossier personnel")).tag(String?.none)
            if let folder, store.projects?.contains(where: { $0.path == folder }) != true { Text(store.worktrees.name(at: folder) ?? Format.name(of: folder)).tag(String?.some(folder)) }
            ForEach(recent) { Text($0.name).tag(String?.some($0.path)) }
          }
          .pickerStyle(.navigationLink)
        }
          .listRowBackground(Ink.card)
        if kind != .shell { EffortPicker(pick: $pick, tool: choices.first { $0.id == tool }?.name ?? tr("l’outil")) }
        if talks, let owner = ToolId(rawValue: tool), accounts(owner).count > 1 { choice(owner) }
        if places.count > 1 {
          Section {
            Picker(tr("Façon de travailler"), selection: Binding { place } set: { wished = $0 }) {
              ForEach(places, id: \.self) { Text(words(of: $0)).tag($0) }
            }
            if place == .copy {
              TextField(tr("Nom de la copie"), text: $copy, prompt: .hint(tr("Nom de la copie, facultatif"))).accessibilityLabel(tr("Nom de la copie, facultatif"))
            }
          } footer: { Note(hint) }
            .listRowBackground(Ink.card)
        }
        if let failure {
          Section {
            FailureView(failure: failure)
            // Dépôt distant illisible : l'utilisateur peut choisir de partir de ce que le serveur a déjà.
            if failure.code == "fetch_failed", place == .copy, let branch = git?.branch {
              Button(tr("Partir de \(branch) en local")) { start(from: branch) }.disabled(isStarting)
            }
          }
          .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        }
      }
      .page()
      // Clavier ouvert, un menu ramène l’écran au champ de la demande : ce qu’il vient d’ajouter plus bas ne se verrait pas.
      .scrollDismissesKeyboard(.immediately)
      .navigationTitle(tr("Nouvelle session")).toolbarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button { start() } label: { if isStarting { ProgressView() } else { Text(kind == .shell ? tr("Ouvrir") : tr("Lancer")).foregroundStyle(.white) } }
            .prominent().disabled(isStarting)
        }
      }
    }
    .interactiveDismissDisabled(isStarting)
    .readsLaunch(launch, into: $pick, store: store)
    .onChange(of: tool) { pick = LaunchPick() }
    .task {
      async let projects: Void = store.read(.projects)
      async let assistants: Void = store.read(.assistants)
      async let tools: Void = store.read(.tools)
      async let accounts: Void = store.read(.accounts)
      async let usage: Void = store.read(.usage)
      _ = await (projects, assistants, tools, accounts, usage)
      if !choices.contains(where: { $0.id == tool }), let first = choices.first { tool = first.id }
    }
    .task(id: store.can("usage.limits")) { await store.askLimits() }
    .onAppear { isWriting = talks && message.isEmpty }
  }

  private var launch: LaunchRequest? {
    guard kind != .shell else { return nil }
    let owner = talks ? ToolId(rawValue: tool) : nil
    return pick.request(kind: kind, assistant: kind == .assistant ? tool : nil, account: owner.flatMap { account($0) }, folder: folder, text: talks ? message : "")
  }

  private func words(of place: Place) -> String {
    switch place { case .here: tr("Sur place"); case .copy: tr("Dans une copie"); case .team: tr("En équipe") }
  }
  private var hint: String {
    switch place {
    case .here: tr("L’agent modifie directement les fichiers du projet.")
    case .copy: [copyStart, (git?.changes ?? 0) > 0 ? tr("Vos modifications en cours n’y sont pas.") : nil].compactMap(\.self).joined(separator: " ")
    case .team: tr("L’agent peut en lancer d’autres, chacun dans sa copie, puis relire et réunir leur travail.")
    }
  }

  /// Un agent qui sait le faire relit d'abord GitHub.
  private var copyStart: String {
    store.can("projects.copies.base")
      ? tr("L’agent a ses propres fichiers et sa branche, à partir de la branche principale de GitHub, relue juste avant.")
      : tr("L’agent a ses propres fichiers et sa branche, à partir du dernier commit.")
  }

  private var choices: [(id: String, name: String)] {
    let known = (store.tools ?? []).filter(\.installed).map { (id: $0.id.rawValue, name: $0.name) }
    let others = (store.assistants ?? []).filter(\.installed).map { (id: $0.id, name: $0.name) }
    // Tant que la liste n'est pas lue, rien ne dit qu'un outil manque.
    return (store.tools == nil ? [("claude", "Claude Code"), ("codex", "Codex")] : known) + others + [("shell", tr("Terminal"))]
  }

  /// Les projets où l'on a travaillé le plus récemment d'abord.
  private var recent: [Project] {
    let used = Dictionary((store.sessions ?? []).map { ($0.projectPath ?? $0.cwd, $0.lastActivityMs ?? $0.createdAtMs) }, uniquingKeysWith: max)
    return (store.projects ?? []).sorted { one, two in
      let (first, second) = (used[one.path] ?? 0, used[two.path] ?? 0)
      return first == second ? one.name.localizedStandardCompare(two.name) == .orderedAscending : first > second
    }
  }

  private func accounts(_ tool: ToolId) -> [Account] { (store.accounts?.accounts ?? []).filter { $0.tool == tool && $0.login != .loggedOut } }

  private func account(_ owner: ToolId) -> String? {
    Advisor.selection(picked: picked, advised: store.advice(for: owner)?.accountId, among: accounts(owner))
  }

  /// Tous les comptes de l'outil, le mieux placé d'abord, avec ce qu'il leur reste.
  private func choice(_ owner: ToolId) -> some View {
    let advised = store.advice(for: owner)?.accountId
    let chosen = account(owner)
    return Section {
      ForEach(store.ranked(owner), id: \.accountId) { advice in
        if let account = store.accounts?.accounts.first(where: { $0.id == advice.accountId }) {
          Button {
            Haptics.tick()
            picked = account.id
          } label: {
            HStack(spacing: 12) {
              AccountRow(account: account, windows: store.windows(of: account), note: account.id == advised ? tr("Conseillé. \(advice.words())") : advice.words())
              Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Ink.accent).opacity(account.id == chosen ? 1 : 0).accessibilityHidden(true)
            }
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(account.id == chosen ? .isSelected : [])
        }
      }
    } header: { SectionTitle(tr("Compte")) }
      .listRowBackground(Ink.card)
  }

  /// `base` : branche locale d'où part la copie, au lieu de la branche principale du dépôt distant.
  private func start(from base: String? = nil) {
    Task {
      (isStarting, failure) = (true, nil)
      defer { isStarting = false }
      do {
        let owner = talks ? ToolId(rawValue: tool) : nil
        let apart = place == .copy ? NewCopy(base: base, fresh: base == nil && store.can("projects.copies.base"), name: copy) : nil
        let request = CreateSession(accountId: owner.flatMap { account($0) }, assistant: kind == .assistant ? tool : nil, copy: apart, cwd: folder, effort: launch.flatMap { pick.effort(for: $0) }, kind: kind, model: launch?.model, team: place == .team)
        let session = try await store.create(request, message: talks ? message.trimmingCharacters(in: .whitespacesAndNewlines) : "")
        Haptics.drop()
        dismiss()
        model.show(session: session.id)
      } catch {
        Haptics.failure()
        withAnimation(.snappy) { failure = error as? Failure ?? .offline }
      }
    }
  }
}
