import MerjaKit
import SwiftUI

/// Les outils du serveur : les installer, les tenir à jour, et ce qui leur manque.
struct ToolsView: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @State private var updatesAlone: Bool?
  @State private var trustsFolders: Bool?
  @State private var lightCaptures: Bool?

  var body: some View {
    List {
      NeedsNotice()
      Loaded(value: store.tools, failure: store.failures[.tools], retry: { await store.read(.tools) }) { tools in
        Section {
          ForEach(tools) { tool in
            ToolRow(target: .tool(tool.id), name: tool.name, state: state(tool), action: action(tool))
          }
          if store.can("accounts"), tools.contains(where: \.installed) { NavigationLink { AccountsView() } label: { LabeledContent(tr("Comptes"), value: toConnect) } }
        }.listRowBackground(Ink.card)
      }
      if updatesAlone != nil || trustsFolders != nil {
        Section {
          if let updatesAlone { Toggle(tr("Mettre à jour automatiquement"), isOn: Binding { updatesAlone } set: { choose(updates: $0) }).tint(Ink.action) }
          if let trustsFolders { Toggle(tr("Approuver les nouveaux dossiers"), isOn: Binding { trustsFolders } set: { choose(trust: $0) }).tint(Ink.action) }
        } footer: {
          Note(tr("Une mise à jour attend qu’aucune session ne se serve de l’outil. Approuver les dossiers évite une question à chaque ouverture, mais un dossier peut contenir des réglages qui lancent du code."))
        }
        .listRowBackground(Ink.card)
      }
      if let lightCaptures {
        Section {
          Toggle(tr("Alléger les captures d’écran"), isOn: Binding { lightCaptures } set: { choose(captures: $0) }).tint(Ink.action)
        } footer: {
          Note(tr("Claude Code et Codex lisent les captures en plus petit, avec les modèles qui y trouvent autant de défauts. Un écran inchangé n’est pas renvoyé. L’original reste intact, et vos propres images ne sont pas touchées."))
        }
        .listRowBackground(Ink.card)
      }
      if let assistants = store.assistants {
        let mine = assistants.filter(\.installed)
        let others = assistants.filter { !$0.installed }
        if !mine.isEmpty {
          Section { ForEach(mine) { one in ToolRow(target: .assistant(one.id), name: one.name, state: one.version ?? tr("Installé"), action: one.updateCommand == nil ? nil : .update) } } header: { SectionTitle(tr("Autres assistants")) }
            .listRowBackground(Ink.card)
        }
        if !others.isEmpty {
          Section { ForEach(others) { one in ToolRow(target: .assistant(one.id), name: one.name, state: one.vendor, action: .install) } } header: { SectionTitle(tr("À installer")) }
            .listRowBackground(Ink.card)
        }
      }
    }
    .page().navigationTitle(tr("Outils IA")).toolbarTitleDisplayMode(.inline)
    .refreshable { await read() }
    .task { await read() }
  }

  private var toConnect: String {
    let count = (store.accounts?.accounts ?? []).count { $0.login == .loggedOut }
    return count == 0 ? "" : tr("\(count) à connecter")
  }

  private func action(_ tool: Tool) -> ToolAct? {
    if !tool.installed { return .install }
    return tool.updateAvailable == true && tool.updateCommand != nil ? .update : nil
  }

  private func state(_ tool: Tool) -> String {
    guard tool.installed else { return tr("Pas encore installé") }
    let version = tool.version ?? tr("version indisponible")
    if tool.updateAvailable == true, let latest = tool.latestVersion { return tr("\(version), la \(latest) est sortie") }
    return tool.updateAvailable == false ? tr("\(version), à jour") : version
  }

  private func read() async {
    async let tools: Void = store.read(.tools)
    async let assistants: Void = store.read(.assistants)
    async let accounts: Void = store.read(.accounts)
    async let needs: Void = store.read(.needs)
    // Un agent plus ancien ne connaît pas ces réglages : ils ne s'affichent pas.
    async let updates = try? store.api.autoUpdate()
    async let trust = try? store.api.trustsFolders()
    async let captures = try? store.api.lightCaptures()
    (updatesAlone, trustsFolders, lightCaptures) = await (updates, trust, captures)
    _ = await (tools, assistants, accounts, needs)
  }

  private func choose(updates: Bool) {
    updatesAlone = updates
    Task { if await model.attempt({ try await store.api.set(autoUpdate: updates) }) == nil { updatesAlone = !updates } }
  }
  private func choose(captures: Bool) {
    lightCaptures = captures
    Task { if await model.attempt({ try await store.api.set(lightCaptures: captures) }) == nil { lightCaptures = !captures } }
  }
  private func choose(trust: Bool) {
    trustsFolders = trust
    Task { if await model.attempt({ try await store.api.set(trustsFolders: trust) }) == nil { trustsFolders = !trust } }
  }
}

/// Un outil, et le travail en cours sur lui.
private struct ToolRow: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  var target: ToolTarget
  var name: String
  var state: String
  var action: ToolAct?
  @State private var isStarting = false
  @State private var isAsking = false

  private var job: Job? { store.jobs.values.filter { $0.subject == target.subject }.max { $0.startedAtMs < $1.startedAtMs } }
  private var isBusy: Bool { isStarting || job?.state == .running }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 1) {
          Text(name).font(.body.weight(.semibold))
          Text(isBusy ? (action == .install ? tr("Installation en cours") : tr("Mise à jour en cours")) : state).font(.subheadline).foregroundStyle(Ink.soft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        if isBusy { ProgressView() } else if let action {
          Button(action == .install ? tr("Installer") : tr("Mettre à jour")) { run(action) }
            .buttonStyle(.bordered).accessibilityLabel(action == .install ? tr("Installer \(name)") : tr("Mettre à jour \(name)"))
        }
      }
      if let job, job.state == .failed { JobTrouble(job: job) }
    }
    .padding(.vertical, 3)
    .confirmationDialog(tr("Mettre à jour \(name) ?"), isPresented: $isAsking, titleVisibility: .visible) {
      Button(tr(using.count, one: "Fermer la session et mettre à jour", many: "Fermer les sessions et mettre à jour")) { run(.update, closing: true) }
      Button(tr("Plus tard"), role: .cancel) {}
    } message: {
      Text(using.count > 1
        ? tr("\(using.count) sessions s’en servent. Merja les rouvre ensuite au même point. Une réponse en cours serait interrompue.")
        : tr("La session « \(using.first.map { $0.title ?? $0.name } ?? name) » s’en sert. Merja les rouvre ensuite au même point. Une réponse en cours serait interrompue."))
    }
  }

  private var using: [Session] { (store.sessions ?? []).filter(target.isUsed) }

  private func run(_ action: ToolAct, closing: Bool = false) {
    isStarting = true
    Task {
      defer { isStarting = false }
      do {
        let job = try await store.api.run(action, target, closing: closing)
        await store.track(job)
        await store.read(.tools)
        await store.read(.assistants)
      } catch let failure as Failure where failure.code == "sessions_open" && !closing { isAsking = true } catch {
        await model.attempt { () async throws -> Void in throw error }
      }
    }
  }
}

/// Un travail qui a échoué, avec ses dernières lignes : de quoi comprendre sans ouvrir de terminal.
struct JobTrouble: View {
  var job: Job
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(tr("L’opération a échoué")).font(.subheadline).foregroundStyle(Ink.danger)
      let end = job.output.split(separator: "\n").suffix(14).joined(separator: "\n")
      if !end.isEmpty {
        DisclosureGroup(tr("Dernières lignes")) { Text(end).font(.caption.monospaced()).latin().textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6) }
          .font(.footnote).foregroundStyle(Ink.soft)
      }
    }
  }
}

/// Ce que seul un administrateur peut ajouter au serveur. Rien ne s'affiche s'il ne manque rien.
struct NeedsNotice: View {
  @Environment(ServerStore.self) private var store
  @State private var door: SignInRequest?

  var body: some View {
    if let needs = store.needs, !needs.missing.isEmpty {
      Section {
        VStack(alignment: .leading, spacing: 10) {
          Text(needs.command == nil ? tr("Il manque un programme sur le serveur") : tr("Une commande reste à lancer sur le serveur")).font(.headline)
          ForEach(needs.missing, id: \.self) { Text(why($0)).font(.subheadline).foregroundStyle(Ink.soft) }
          if let command = needs.command {
            Text(command).font(.footnote.monospaced()).latin().textSelection(.enabled)
            if needs.canRun { Button { door = .needs } label: { Text(tr("Ouvrir un terminal")).frame(maxWidth: .infinity) }.listButton() } else {
              Text(tr("Elle demande les droits administrateur, que votre compte ne semble pas avoir.")).font(.subheadline).foregroundStyle(Ink.soft)
            }
          }
        }
        .padding(.vertical, 6)
        .signIn($door, store: store) { for part in [ServerStore.Part.needs, .health, .tools, .projects] { await store.read(part) } }
      }
      .listRowBackground(Ink.card)
    }
  }

  private func why(_ need: Need) -> String {
    switch need {
    case .linger: tr("Sans elle, le serveur arrête vos sessions quand vous vous déconnectez.")
    case .git: tr("Git manque pour suivre vos projets.")
    case .curl: tr("curl manque pour installer Claude Code et Codex.")
    case .unknown: tr("Un programme manque.")
    }
  }
}
