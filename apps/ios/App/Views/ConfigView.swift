import MerjaKit
import SwiftUI

/// Les serveurs MCP et les consignes du serveur. Ils se lisent ; seule une connexion à un serveur MCP se fait ici.
struct ConfigView: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @State private var isOnInstructions = false
  @State private var servers: McpServers?
  @State private var check: McpCheck?
  @State private var files: [InstructionFile]?
  @State private var failure: Failure?
  @State private var door: SignInRequest?

  var body: some View {
    List {
      Picker(tr("Type de réglages"), selection: $isOnInstructions) {
        Text("MCP").tag(false)
        Text(tr("Consignes")).tag(true)
      }
      .pickerStyle(.segmented).bare()
      if isOnInstructions { Loaded(value: files, failure: failure, retry: read, content: instructions) } else { Loaded(value: servers, failure: failure, retry: read, content: list) }
    }
    .page().navigationTitle(tr("MCP et consignes")).toolbarTitleDisplayMode(.inline)
    .refreshable { await read() }
    .task { await read() }
    .signIn($door, store: store) { await look(again: true) }
  }

  @ViewBuilder private func list(_ servers: McpServers) -> some View {
    if servers.servers.isEmpty { Quiet(title: tr("Aucun serveur MCP"), message: tr("Un serveur MCP donne à vos agents un outil de plus, par exemple un agenda. Demandez à l’agent d’en ajouter un, puis revenez ici.")).bare() }
    ForEach([Scope.user, .plugin, .local, .project, .unknown], id: \.self) { scope in
      let mine = servers.servers.filter { $0.scope == scope }
      if !mine.isEmpty {
        Section { ForEach(Array(mine.enumerated()), id: \.offset) { row($1, check?.state(of: $1)) } } header: { SectionTitle(title(scope)) }.listRowBackground(Ink.card)
      }
    }
    if let others = check?.others(than: servers.servers), !others.isEmpty {
      Section { ForEach(others, id: \.self) { one in row(one.name, account(one.accountId, one.tool), one) } } header: { SectionTitle(tr("Fournis par votre compte ou une extension")) }.listRowBackground(Ink.card)
    }
    if let check {
      Section {
        if check.checking { HStack(spacing: 10) { ProgressView(); Text(tr("Vérification des connexions")) } } else { Button(tr("Vérifier maintenant")) { Task { await look(again: true) } } }
      } footer: { if let at = check.checkedAtMs, !check.checking { Note(tr("Vérifié \(Format.when(ms: at))")) } }.listRowBackground(Ink.card)
    }
    ForEach(servers.problems, id: \.path) { Text(tr("Un fichier n’a pas pu être lu : \($0.path)")).font(.footnote).foregroundStyle(Ink.soft).bare() }
  }

  private func row(_ server: McpServer, _ health: McpHealth?) -> some View {
    let place = server.projectPath.map(Format.name(of:)) ?? account(server.accountId, server.tool)
    let way = server.command ?? server.origin
    return row(server.name, [place, way, server.enabled == false ? tr("désactivé") : nil].compactMap(\.self).joined(separator: ", "), health)
  }

  private func row(_ name: String, _ detail: String, _ health: McpHealth?) -> some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(.body.weight(.semibold))
        Text(detail).font(.subheadline).foregroundStyle(Ink.soft)
        if let health { Text(words(health.state)).font(.subheadline).foregroundStyle(tint(health.state)) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      if let health, health.state == .needsLogin || health.state == .failed { Button(tr("Se connecter")) { door = .mcp(health) }.buttonStyle(.bordered).accessibilityLabel(tr("Se connecter à \(name)")) }
    }
    .padding(.vertical, 2)
  }

  @ViewBuilder private func instructions(_ files: [InstructionFile]) -> some View {
    if files.isEmpty { Quiet(title: tr("Aucune consigne"), message: tr("Ajoutez un fichier CLAUDE.md ou AGENTS.md pour guider vos agents.")).bare() } else {
      Section {
        ForEach(files, id: \.id) { file in
          NavigationLink { InstructionView(file: file) } label: {
            VStack(alignment: .leading, spacing: 2) {
              Text(file.projectPath.map(Format.name(of:)) ?? tr("Pour tous vos projets")).font(.body.weight(.semibold))
              Text([file.name, file.tool.name, file.modifiedAtMs.map { tr("modifié \(Format.when(ms: $0))") }].compactMap(\.self).joined(separator: ", ")).font(.subheadline).foregroundStyle(Ink.soft)
            }
            .padding(.vertical, 2)
          }
        }
      } footer: { Note(tr("Ces fichiers se lisent ici. Pour les changer, demandez-le à un agent.")) }.listRowBackground(Ink.card)
    }
  }

  private func title(_ scope: Scope) -> String {
    switch scope {
    case .user: tr("Pour tous vos projets")
    case .project, .local: scope == .project ? tr("Dans un projet") : tr("Dans un projet, pour vous seul")
    case .plugin: tr("Extensions")
    case .unknown: tr("Autres")
    }
  }

  private func words(_ state: McpState) -> String {
    switch state {
    case .connected: tr("Connecté")
    case .signedIn: tr("Compte relié")
    case .needsLogin: tr("À reconnecter")
    case .failed: tr("Ne répond pas")
    case .pending: tr("À approuver")
    case .disabled: tr("Désactivé")
    case .unknown: tr("Non vérifié")
    }
  }

  private func tint(_ state: McpState) -> Color {
    switch state {
    case .connected, .signedIn: Ink.ok
    case .needsLogin, .failed: Ink.danger
    default: Ink.soft
    }
  }

  private func account(_ id: String?, _ tool: ToolId) -> String {
    let known = store.accounts?.accounts.first { $0.id == id }
    guard let known, (store.accounts?.accounts ?? []).count(where: { $0.tool == tool }) > 1 else { return tool.name }
    return "\(tool.name), \(known.shownName)"
  }

  private func read() async {
    failure = nil
    if store.accounts == nil { await store.read(.accounts) }
    do {
      async let found = store.api.mcpServers()
      async let listed = store.api.instructions()
      (servers, files) = try await (found, listed)
    } catch is CancellationError { return } catch { failure = error as? Failure ?? .offline }
    await look(again: false)
  }

  /// Une vérification interroge chaque serveur : l'agent répond tout de suite, puis complète.
  private func look(again: Bool) async {
    guard var now = try? await store.api.mcpCheck(again: again) else { return }
    check = now
    while now.checking, !Task.isCancelled {
      try? await Task.sleep(for: .seconds(2))
      guard let next = try? await store.api.mcpCheck() else { return }
      (now, check) = (next, next)
    }
  }
}

private struct InstructionView: View {
  @Environment(ServerStore.self) private var store
  var file: InstructionFile
  @State private var content: InstructionContent?
  @State private var failure: Failure?

  var body: some View {
    ScrollView {
      Group {
        if let content {
          VStack(alignment: .leading, spacing: 16) {
            if content.content.isEmpty { Text(tr("Ce fichier est vide.")).foregroundStyle(Ink.soft) } else { MarkdownView(text: content.content) }
            if content.truncated { Text(tr("Seul le début est affiché. Lisez le reste sur le serveur.")).font(.footnote).foregroundStyle(Ink.soft) }
          }
        } else if let failure { FailureView(failure: failure) { await read() } } else { ProgressView().controlSize(.large).padding(.top, 60) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(20)
    }
    .background(Ink.page)
    .navigationTitle(file.projectPath.map(Format.name(of:)) ?? file.name).toolbarTitleDisplayMode(.inline)
    .task { await read() }
  }

  private func read() async {
    do { (content, failure) = (try await store.api.instructions(file.id), nil) } catch is CancellationError {} catch { failure = error as? Failure ?? .offline }
  }
}
