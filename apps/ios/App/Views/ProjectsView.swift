import MerjaKit
import SwiftUI

struct ProjectsView: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @State private var search = ""
  @State private var isAdding = false

  var body: some View {
    NavigationStack(path: Binding { model.paths[.projects] ?? [] } set: { model.paths[.projects] = $0 }) {
      List {
        Loaded(value: store.projects, failure: store.failures[.projects], retry: { await store.read(.projects) }) { projects in
          let found = sorted(projects)
          if projects.isEmpty { Quiet(title: tr("Aucun projet"), message: tr("Ajoutez-en un avec le bouton +, depuis GitHub ou à partir de rien.")).bare() } else if found.isEmpty { ContentUnavailableView.search(text: search).bare() }
          Section { ForEach(found) { project in NavigationLink(value: Route.project(project.id)) { ProjectRow(project: project, working: working(in: project)) }.rowCard() } }
        }
      }
      .listStyle(.insetGrouped).page()
      .searchable(text: $search, prompt: tr("Chercher un projet"))
      .refreshable { await store.read(.projects) }
      .navigationTitle(tr("Projets"))
      .toolbar { Button(tr("Ajouter un projet"), systemImage: "plus") { isAdding = true } } // fr : « plus » est un nom de symbole
      .sheet(isPresented: $isAdding) { AddProjectView { made in model.paths[.projects] = [.project(made)] }.environment(model).environment(store).tint(Ink.accent) }
      .navigationDestination(for: Route.self) { Destination(route: $0) }
    }
    .task { await store.read(.projects) }
  }

  private func working(in project: Project) -> Int { (store.sessions ?? []).count { $0.mood == .working && $0.belongs(to: project.path) } }

  /// Le travail le plus récent d'abord.
  private func sorted(_ projects: [Project]) -> [Project] {
    projects.filter { search.isEmpty || $0.name.localizedStandardContains(search) }
      .sorted { ($0.git?.lastCommit?.committedAtMs ?? 0) > ($1.git?.lastCommit?.committedAtMs ?? 0) }
  }
}

private struct ProjectRow: View {
  var project: Project
  var working: Int

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(project.name).font(.body.weight(.semibold)).lineLimit(1)
          if working > 0 { LivingDrop(size: 18) }
        }
        if let git = project.git {
          Label(git.branch ?? tr("Détaché"), systemImage: "arrow.triangle.branch").font(.subheadline).foregroundStyle(Ink.soft).lineLimit(1).labelIconToTitleSpacing(4)
          if let commit = git.lastCommit { Text(commit.subject).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(1) }
        } else { Text(tr("Sans historique Git")).font(.subheadline).foregroundStyle(Ink.soft) }
      }
      Spacer(minLength: 8)
      VStack(alignment: .trailing, spacing: 3) {
        if let commit = project.git?.lastCommit { Text(Format.ago(ms: commit.committedAtMs)).font(.subheadline).foregroundStyle(Ink.soft) }
        if let changes = project.git?.changes, changes > 0 { Text(Format.plural(changes, "modifié", "modifiés")).font(.caption.weight(.medium)).foregroundStyle(Ink.accent) }
      }
    }
    .padding(.vertical, 3)
    .accessibilityElement(children: .combine)
  }
}

extension GitSummary {
  var changes: Int { conflicted + modified + staged + untracked }
}

struct ProjectView: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  var id: String
  @State private var detail: ProjectDetail?
  @State private var failure: Failure?
  @State private var graph: Graph?
  @State private var branches: [Branch]?
  @State private var visit: SiteVisit?
  @State private var removing: Worktree?
  @State private var labelling: Labelling?

  /// La copie dont on écrit le nom et la note.
  private struct Labelling: Identifiable {
    var path: String
    var automatic: String
    var opened: WorktreeLabel
    var id: String { path }
  }

  var body: some View {
    List {
      Loaded(value: detail, failure: failure, retry: read) { project in
        if let git = project.git { Section { GitState(git: git, name: store.worktrees.main(project.id)?.name).rowCard() } }
        let sites = store.sites.filter { $0.projectId == project.id }
        if !sites.isEmpty {
          Section {
            ForEach(sites, id: \.port) { site in Button { visit = SiteVisit(site, store: store) } label: { SiteRow(site: site) }.buttonStyle(.plain).rowCard() }
          } header: { SectionTitle(tr("Apps en développement")) }
        }
        let sessions = (store.sessions ?? []).filter { $0.belongs(to: project.path) }.byTeam
        if !sessions.isEmpty {
          Section {
            ForEach(sessions) { session in
              NavigationLink(value: Route.session(session.id)) { SessionRow(session: session, line: store.line(session.id)) }
                .padding(.leading, sessions.contains { $0.id == session.lead } ? 22 : 0).rowCard()
            }
          } header: { SectionTitle(tr("Sessions ici")) }
        }
        if store.can("projects.weight") {
          Section { NavigationLink(value: Route.weight(project: id)) { Label(WeightWords.title, systemImage: "scalemass") }.rowCard() }
        }
        if !project.files.isEmpty {
          Section {
            if store.can("projects.commit") {
              NavigationLink(value: Route.review(project: id, folder: nil, session: nil)) { Label(tr("Relire et enregistrer"), systemImage: "checklist").foregroundStyle(Ink.accent) }.rowCard()
            }
            ForEach(project.files, id: \.path) { ChangedRow(file: $0).rowCard() }
            if project.filesTruncated { Text(tr("La suite se lit sur le serveur.")).font(.footnote).foregroundStyle(Ink.soft).rowCard() }
          } header: { SectionTitle(tr("Pas encore enregistré"), count: project.files.count) }
        }
        if let commits = graph?.commits, !commits.isEmpty {
          Section { ForEach(commits.prefix(25), id: \.commit.hash) { CommitRow(entry: $0).rowCard() } } header: { SectionTitle(tr("Derniers commits")) }
        }
        if let local = branches?.filter({ !$0.remote }), local.count > 1 {
          Section { ForEach(local, id: \.name) { BranchRow(branch: $0).rowCard() } } header: { SectionTitle(tr("Branches"), count: local.count) }
        }
        // Une copie seule se montre si elle porte un nom ou une note : c'est ici qu'ils se retirent.
        if project.worktrees.count > 1 || project.worktrees.contains(where: { labelled($0.path) }) {
          Section {
            ForEach(project.worktrees, id: \.path) { copy in
              let detail = store.worktrees.detail(id, copy.path)
              VStack(alignment: .leading, spacing: 1) {
                if let name = detail?.name {
                  Text(name).font(.body)
                  Text(copy.branch ?? tr("Détaché")).font(.subheadline).foregroundStyle(Ink.soft)
                } else {
                  Text(copy.branch ?? tr("Détaché")).font(.body)
                }
                Text(copy.path).font(.caption).foregroundStyle(Ink.soft).lineLimit(1).truncationMode(.head)
                if let note = detail?.note { Text(note).font(.footnote).foregroundStyle(Ink.soft).lineLimit(2) }
              }
              .rowCard()
              .swipeActions { actions(copy, tint: true) }
              .contextMenu { actions(copy, tint: false) }
            }
          } header: { SectionTitle(tr("Copies de travail")) }
        }
      }
    }
    .listStyle(.insetGrouped).page()
    .navigationTitle(detail?.name ?? id).toolbarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button(tr("Nouvelle session ici"), systemImage: "plus") { model.sheet = .newSession(folder: detail?.path, draft: "") }.prominent().disabled(detail == nil) // fr : « plus » est un nom de symbole
      }
    }
    .refreshable { await read() }
    .task { await read() }
    .task { await store.followSites() }
    .onAppear { store.showing(project: id) }
    .onDisappear { store.leaving(project: id) }
    .fullScreenCover(item: $visit) { SiteView(visit: $0) }
    .sheet(item: $labelling) { copy in
      WorktreeLabelForm(project: id, path: copy.path, automatic: copy.automatic, opened: copy.opened).environment(store).environment(model).tint(Ink.accent)
    }
    .onChange(of: store.projects) { Task { await read() } }
    .confirmationDialog(tr("Retirer la copie « \(removing.map(name) ?? "") » ?"), isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, titleVisibility: .visible, presenting: removing) { copy in
      Button(tr("Retirer la copie"), role: .destructive) { remove(copy) }
    } message: { _ in Text(tr("Son dossier est effacé du serveur, avec les fichiers que Git ignore. Rien n’est retiré si elle contient du travail non enregistré, et sa branche reste si elle n’est pas fusionnée.")) }
  }

  private func automaticName(_ copy: Worktree) -> String { copy.branch ?? Format.name(of: copy.path) }
  private func name(_ copy: Worktree) -> String { store.worktrees.detail(id, copy.path)?.name ?? automaticName(copy) }

  private func labelled(_ path: String) -> Bool {
    let detail = store.worktrees.detail(id, path)
    return detail?.name != nil || detail?.note != nil
  }

  @ViewBuilder private func actions(_ copy: Worktree, tint: Bool) -> some View {
    Button(tr("Session ici"), systemImage: "plus") { model.sheet = .newSession(folder: copy.path, draft: "") }.tint(tint ? Ink.accent : nil) // fr : « plus » est un nom de symbole
    // Sans la note actuelle sous les yeux, l'enregistrer l'effacerait : rien tant qu'elle n'est pas lue.
    if store.can("projects.labels"), let detail = store.worktrees.detail(id, copy.path) {
      Button(tr("Nom et note"), systemImage: "pencil") {
        labelling = Labelling(path: copy.path, automatic: automaticName(copy), opened: WorktreeLabel(name: detail.name, note: detail.note))
      }.tint(tint ? Ink.action : nil)
      if !tint, detail.name != nil {
        Button(tr("Revenir au nom automatique"), systemImage: "arrow.uturn.backward") { restore(copy) }
      }
    }
    if !copy.main, store.can("projects.commit") {
      Button(tr("Relire et enregistrer"), systemImage: "checklist") { model.paths[model.tab, default: []].append(.review(project: id, folder: copy.path, session: nil)) }.tint(tint ? Ink.water : nil)
    }
    if !copy.main, store.can("projects.copies") {
      Button(tr("Retirer"), systemImage: "trash", role: tint ? nil : .destructive) { removing = copy }.tint(tint ? Ink.danger : nil)
    }
  }

  private func restore(_ copy: Worktree) {
    guard let label = store.worktrees.detail(id, copy.path)?.automaticLabel else { return }
    Task {
      await model.attempt { try await store.api.label(id, copy.path, label) }
      await store.read(.worktrees)
    }
  }

  private func remove(_ copy: Worktree) {
    Task {
      await model.attempt { _ = try await store.api.removeCopy(id, copy.path) }
      await read()
    }
  }

  private func read() async {
    async let graph = try? store.api.graph(id)
    async let branches = try? store.api.branches(id)
    async let names: Void = store.read(.worktrees)
    do { (detail, failure) = (try await store.api.project(id), nil) } catch is CancellationError { return } catch { failure = error as? Failure ?? .offline }
    if let next = await graph { self.graph = next }
    if let next = await branches { self.branches = next }
    await names
  }

  private struct GitState: View {
    var git: GitSummary
    /// Le nom du dossier principal, s'il en a un.
    var name: String?

    var body: some View {
      VStack(alignment: .leading, spacing: 6) {
        if let name {
          Text(name).font(.headline)
          Label(git.branch ?? tr("Détaché"), systemImage: "arrow.triangle.branch").font(.subheadline).foregroundStyle(Ink.soft).labelIconToTitleSpacing(4)
        } else {
          Label(git.branch ?? tr("Détaché"), systemImage: "arrow.triangle.branch").font(.headline).labelIconToTitleSpacing(6)
        }
        Text(sentence).font(.subheadline).foregroundStyle(git.conflicted > 0 ? Ink.danger : Ink.soft)
      }
      .padding(.vertical, 2)
    }

    private var sentence: String {
      if git.conflicted > 0 { return tr("\(Format.plural(git.conflicted, "fichier en conflit", "fichiers en conflit")) à régler") }
      var parts: [String] = []
      if git.changes > 0 { parts.append(Format.plural(git.changes, "fichier modifié", "fichiers modifiés")) }
      if let ahead = git.ahead, ahead > 0 { parts.append(tr("\(Format.plural(ahead, "commit", "commits")) à envoyer")) }
      if let behind = git.behind, behind > 0 { parts.append(tr("\(Format.plural(behind, "commit", "commits")) à récupérer")) }
      if parts.isEmpty { return git.upstream == nil ? tr("Rien à enregistrer. Branche jamais envoyée.") : tr("À jour avec le dépôt distant") }
      return Format.list(parts)
    }
  }
}

/// Le nom et la note d'une copie. L'échec laisse la feuille et ce qui est écrit.
private struct WorktreeLabelForm: View {
  @Environment(ServerStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  var project: String
  var path: String
  /// Ce qui s'affiche sans nom choisi.
  var automatic: String
  /// Les valeurs à l'ouverture : elles disent ce que l'utilisateur a touché.
  var opened: WorktreeLabel
  @State private var name: String
  @State private var note: String
  @State private var isSaving = false
  @State private var failure: Failure?

  init(project: String, path: String, automatic: String, opened: WorktreeLabel) {
    (self.project, self.path, self.automatic, self.opened) = (project, path, automatic, opened)
    _name = State(initialValue: opened.name ?? "")
    _note = State(initialValue: opened.note ?? "")
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField(tr("Nom"), text: $name, prompt: .hint(automatic)).accessibilityLabel(tr("Nom"))
        } footer: { Note(tr("Sans nom, le nom automatique est affiché.")) }
          .listRowBackground(Ink.card)
        Section {
          TextField(tr("Note"), text: $note, prompt: .hint(tr("Note")), axis: .vertical).lineLimit(3...10).accessibilityLabel(tr("Note"))
        }
        .listRowBackground(Ink.card)
        if let failure { Section { FailureView(failure: failure) }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
      }
      .page()
      .navigationTitle(tr("Nom et note")).toolbarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button { save() } label: { if isSaving { ProgressView() } else { Text(tr("Enregistrer")).foregroundStyle(.white) } }
            .prominent().disabled(isSaving || store.link != .online)
        }
      }
    }
    .presentationDetents([.medium, .large])
  }

  private func save() {
    let detail = store.worktrees.detail(project, path)
    let current = detail.map { WorktreeLabel(name: $0.name, note: $0.note) } ?? opened
    let label = WorktreeLabel.edited(name: name, note: note, opened: opened, current: current)
    Task {
      (isSaving, failure) = (true, nil)
      defer { isSaving = false }
      do {
        try await store.api.label(project, path, label)
        await store.read(.worktrees)
        Haptics.drop()
        dismiss()
      } catch {
        Haptics.failure()
        let found = error as? Failure ?? .offline
        failure = found.code == "invalid_label" ? Failure("invalid_worktree_label", detail: found.detail) : found
      }
    }
  }
}

private struct ChangedRow: View {
  var file: ChangedFile

  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 1) {
        Text(Format.name(of: file.path)).font(.body).lineLimit(1)
        Text(file.path).font(.caption).foregroundStyle(Ink.soft).lineLimit(1).truncationMode(.head)
      }
      Spacer(minLength: 8)
      Text(word).font(.subheadline).foregroundStyle(file.change == .conflicted ? Ink.danger : Ink.soft)
    }
    .accessibilityElement(children: .combine)
  }

  private var word: String { file.staged ? tr("\(file.change.word), prêt") : file.change.word }
}

extension ChangeKind {
  var word: String {
    switch self {
    case .added: tr("ajouté")
    case .modified: tr("modifié")
    case .deleted: tr("supprimé")
    case .renamed: tr("renommé")
    case .untracked: tr("nouveau")
    case .conflicted: tr("en conflit")
    case .unknown: tr("changé")
    }
  }
}

private struct CommitRow: View {
  var entry: GraphCommit

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(entry.commit.subject).font(.body).lineLimit(2)
      HStack(spacing: 6) {
        Text(Format.joined([entry.commit.author, Format.ago(ms: entry.commit.committedAtMs)])).lineLimit(1)
        ForEach(entry.refs.filter { !$0.remote }.prefix(2), id: \.name) { Text($0.name).fontWeight(.medium).foregroundStyle(Ink.accent).lineLimit(1) }
      }
      .font(.subheadline).foregroundStyle(Ink.soft)
    }
    .contextMenu { Button(tr("Copier l’identifiant"), systemImage: "doc.on.doc") { UIPasteboard.general.string = entry.commit.hash } }
    .accessibilityElement(children: .combine)
  }
}

private struct BranchRow: View {
  var branch: Branch

  var body: some View {
    HStack {
      VStack(alignment: .leading, spacing: 1) {
        Text(branch.name).font(.body.weight(branch.current ? .semibold : .regular)).lineLimit(1).truncationMode(.middle)
        if let commit = branch.lastCommit { Text(commit.subject).font(.caption).foregroundStyle(Ink.soft).lineLimit(1) }
      }
      Spacer(minLength: 8)
      if branch.current { Text(tr("active")).font(.subheadline).foregroundStyle(Ink.soft) } else if let commit = branch.lastCommit { Text(Format.ago(ms: commit.committedAtMs)).font(.subheadline).foregroundStyle(Ink.soft) }
    }
    .accessibilityElement(children: .combine)
  }
}
