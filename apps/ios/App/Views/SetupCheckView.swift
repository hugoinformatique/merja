import MerjaKit
import MerjaSSH
import SwiftUI

/// « Copier » en toutes lettres, sur toute la ligne.
struct CopyRow: View {
  var text: String
  var label: String
  @State private var copied = false

  var body: some View {
    Button(copied ? "Copié" : label, systemImage: copied ? "checkmark" : "doc.on.doc") {
      UIPasteboard.general.string = text
      Haptics.tick()
      copied = true
    }
    .frame(minHeight: 44)
    .task(id: copied) {
      guard copied else { return }
      try? await Task.sleep(for: .seconds(1.4))
      copied = false
    }
  }
}

/// Une commande à lancer soi-même : Merja ne la lance jamais.
private struct CommandRows: View {
  var command: String
  var flow: SetupFlow

  var body: some View {
    Text(command).font(.footnote.monospaced()).textSelection(.enabled)
    CopyRow(text: command, label: "Copier la commande")
    Button("Ouvrir un terminal") { flow.path.append(.terminal(command)) }.frame(minHeight: 44)
  }
}

struct SetupCheck: View {
  @Environment(AppModel.self) private var model
  var flow: SetupFlow

  var body: some View {
    List {
      if let failure = flow.checkFailure {
        Section {
          FailureView(failure: failure) { await flow.survey() }
          if failure.code.hasPrefix("ssh_") { Button("Se reconnecter") { flow.reconnect() }.listButton() }
        }
        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
      }
      if let facts = flow.facts { details(facts) } else if flow.checkFailure == nil {
        Section {
          HStack(spacing: 12) {
            ProgressView()
            Text("Merja regarde le serveur")
          }
          .accessibilityElement(children: .combine)
        }
        .listRowBackground(Ink.card)
      }
    }
    .page()
    .navigationTitle("Vérification").toolbarTitleDisplayMode(.inline)
    // Relu à chaque retour, du terminal par exemple.
    .task { await flow.survey() }
  }

  @ViewBuilder private func details(_ facts: ServerFacts) -> some View {
    Section {
      LabeledContent("Nom", value: facts.host.isEmpty ? "Inconnu" : facts.host)
      LabeledContent("Système", value: facts.distro ?? "Inconnu")
      LabeledContent("Mémoire", value: size(facts.memoryMB, or: "Inconnue"))
      LabeledContent("Disque libre", value: size(facts.diskFreeMB, or: "Inconnu"))
    }
    .listRowBackground(Ink.card)
    if facts.arch.isEmpty {
      Section { FailureView(failure: Failure("setup_unsupported")) }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
    } else {
      let blocking = ServerSetup.advice(facts, linger: facts.linger).first { $0.kind != .linger }
      if facts.tailscaleIPs.isEmpty {
        Section {
          VStack(alignment: .leading, spacing: 6) {
            Text(facts.tailscale ? "Tailscale n’est pas connecté sur le serveur" : "Tailscale manque sur le serveur").font(.headline)
            Text("L’iPhone joint le serveur par ce réseau privé. Lancez cette commande, puis connectez le même compte que sur cet iPhone.").foregroundStyle(Ink.soft)
          }
          if let blocking { CommandRows(command: blocking.command, flow: flow) }
        }
        .listRowBackground(Ink.card)
      }
      let worth = remarks(facts)
      if !worth.isEmpty {
        Section { ForEach(worth, id: \.self) { Text($0) } }.listRowBackground(Ink.card)
      }
      Section {
        Button { flow.start(into: model) } label: {
          Text(facts.agent ? "Relier ce serveur" : "Installer Merja").frame(maxWidth: .infinity)
        }
        .listButton().disabled(facts.tailscaleIPs.isEmpty)
      } footer: {
        Note(facts.agent
          ? "Merja est déjà installé sur ce serveur. Sa version ne change pas."
          : "L’agent de Merja s’installe dans votre dossier personnel, sans droits administrateur, et n’est joignable que par votre réseau Tailscale.")
          .padding(.horizontal, 16).padding(.top, 10)
      }
      .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
    }
  }

  private func remarks(_ facts: ServerFacts) -> [String] {
    let said: [(ServerFacts.Note, String)] = [
      (.root, "Vous êtes root : les agents auront tous les droits sur ce serveur."),
      (.lowMemory, "La mémoire est faible pour Claude Code."),
      (.lowDisk, "Le disque est presque plein."),
      (.gitMissing, "Git n’est pas installé. Les agents en ont besoin pour les projets."),
      (.noSystemd, "Sans systemd, Merja ne repartira peut-être pas après un redémarrage."),
    ]
    return said.filter { facts.notes.contains($0.0) }.map(\.1)
  }

  private func size(_ megabytes: Int?, or unknown: String) -> String {
    guard let megabytes else { return unknown }
    if megabytes < 1024 { return "\(megabytes) Mo" }
    return "\((Double(megabytes) / 1024).formatted(.number.precision(.fractionLength(0...1)))) Go"
  }
}

struct SetupInstall: View {
  @Environment(AppModel.self) private var model
  var flow: SetupFlow
  @State private var isCancelling = false
  @State private var hasLeftForTerminal = false

  /// `nil` : la liaison, qui se fait sur l'iPhone après les étapes du serveur.
  private var rows: [SetupStep?] {
    guard let facts = flow.facts else { return [nil] }
    if facts.agent && !flow.steps.contains(.notice) { return [.check, nil] }
    var fetch: [SetupStep?] = facts.curl || facts.wget ? [.download] : []
    if fetch.isEmpty || flow.steps.contains(.upload) { fetch.append(.upload) }
    return [.notice] + fetch + [.verify, .install, .check, .clean, nil]
  }

  var body: some View {
    List {
      Section {
        ForEach(rows, id: \.self) { step in row(step) }
      }
      .listRowBackground(Ink.card)
      switch flow.install {
      case .needsLinger(let advice):
        Section {
          VStack(alignment: .leading, spacing: 6) {
            Text("Gardez Merja en marche").font(.headline)
            Text("Sans ce réglage, le serveur arrête Merja quand la connexion se ferme.").foregroundStyle(Ink.soft)
            if flow.isStillStopping { Text("Le réglage n’est pas encore actif.").foregroundStyle(Ink.warn) }
          }
          CommandRows(command: advice.command, flow: flow)
          Button("Vérifier") { Task { await flow.checkLinger(into: model) } }.frame(minHeight: 44)
          Button("Continuer sans ce réglage") { flow.proceed(into: model) }.frame(minHeight: 44)
        }
        .listRowBackground(Ink.card)
      case .failed(let failure):
        Section {
          FailureView(failure: failure) { flow.retry(into: model) }
          if failure.code.hasPrefix("ssh_") { Button("Se reconnecter") { flow.reconnect() }.listButton() }
        }
        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
      default: EmptyView()
      }
    }
    .page()
    .navigationTitle("Installation").toolbarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(flow.isInstalling)
    .toolbar {
      if flow.isInstalling {
        ToolbarItem(placement: .cancellationAction) { Button("Annuler") { isCancelling = true } }
      }
    }
    .confirmationDialog("Annuler l’installation ?", isPresented: $isCancelling, titleVisibility: .visible) {
      Button("Annuler l’installation", role: .destructive) { flow.cancel() }
      Button("Continuer", role: .cancel) {}
    }
    .onDisappear { hasLeftForTerminal = true }
    // Au retour du terminal, le réglage se relit tout seul.
    .onAppear { if hasLeftForTerminal { Task { await flow.checkLinger(into: model) } } }
  }

  private func row(_ step: SetupStep?) -> some View {
    let order = rows
    let current = flow.isLinking ? order.count - 1 : flow.steps.last.flatMap { order.firstIndex(of: $0) }
    let index = order.firstIndex(of: step) ?? 0
    let isDone = flow.install == .done || current.map { index < $0 } == true || (step != nil && isPast)
    let isCurrent = !isDone && current == index && flow.isInstalling
    return HStack(spacing: 12) {
      ZStack {
        if isCurrent { LivingDrop(size: 24) } else {
          Image(systemName: isDone ? "checkmark.circle.fill" : "circle").foregroundStyle(isDone ? Ink.ok : Ink.soft)
        }
      }
      .frame(width: 26, height: 26).accessibilityHidden(true)
      Text(words(step)).foregroundStyle(isDone || isCurrent ? .primary : Ink.soft)
    }
    .frame(minHeight: 32)
    .accessibilityElement(children: .combine)
    .accessibilityValue(isDone ? "Fait" : isCurrent ? "En cours" : "À venir")
  }

  /// Le serveur a fini sa part : il attend un réglage, ou la liaison seule a échoué.
  private var isPast: Bool {
    if case .needsLinger = flow.install { return true }
    return flow.isLinking
  }

  private func words(_ step: SetupStep?) -> String {
    switch step {
    case .notice?: "Chercher la dernière version"
    case .download?: "Télécharger Merja sur le serveur"
    case .upload?: "Envoyer Merja depuis l’iPhone"
    case .verify?: "Vérifier la signature"
    case .install?: "Installer"
    case .check?: flow.facts?.agent == true && !flow.steps.contains(.notice) ? "Demander un accès au serveur" : "Vérifier que Merja tourne"
    case .clean?: "Retirer les fichiers temporaires"
    case nil: "Relier cet iPhone"
    }
  }
}

struct SetupDone: View {
  @Environment(AppModel.self) private var model
  var flow: SetupFlow
  @State private var hasRead = false

  /// `nil` : la liste des outils n'a pas été lue.
  private var hasTool: Bool? {
    let tools: [Tool]? = model.store?.tools
    return tools.map { $0.contains(where: \.installed) }
  }

  private var next: String {
    switch hasTool {
    case true?: "Confiez une première tâche à un agent."
    case false?: "Il reste à installer Claude Code ou Codex pour confier une première tâche."
    case nil: "Merja n’a pas pu lire les outils du serveur."
    }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        DropMark(mood: .done, size: 56)
        Text("Votre serveur est prêt").font(.largeTitle.weight(.bold)).fixedSize(horizontal: false, vertical: true)
        if !hasRead { ProgressView() } else {
          Text(next).foregroundStyle(Ink.soft)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(24)
    }
    .background(Ink.page)
    .safeAreaBar(edge: .bottom) {
      if hasRead {
        VStack(spacing: 10) {
          if hasTool == true {
            Button { model.sheet = nil } label: { Text("Voir mes agents").frame(maxWidth: .infinity) }.prominent()
          } else {
            Button { flow.path.append(.tools) } label: {
              Text(hasTool == false ? "Installer Claude Code ou Codex" : "Voir les outils").frame(maxWidth: .infinity)
            }
            .prominent()
            Button { model.sheet = nil } label: { Text("Plus tard").frame(maxWidth: .infinity) }.buttonStyle(.glass)
          }
        }
        .controlSize(.extraLarge).padding(.horizontal, 22).padding(.vertical, 12)
      }
    }
    .navigationBarBackButtonHidden()
    .task {
      await model.store?.read(.tools)
      hasRead = true
      await model.afterLinking()
    }
  }
}
