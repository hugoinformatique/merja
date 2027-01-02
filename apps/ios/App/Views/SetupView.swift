import MerjaKit
import SwiftUI

/// Configurer un serveur Linux depuis l'iPhone : une étape par écran.
struct SetupView: View {
  @Environment(AppModel.self) private var model
  @Bindable var flow: SetupFlow

  var body: some View {
    NavigationStack(path: $flow.path) {
      SetupMachines(flow: flow)
        .navigationDestination(for: SetupPage.self) { page in
          switch page {
          case .tailscaleKey: SetupTailscaleKey(flow: flow)
          case .access: SetupAccess(flow: flow)
          case .check: SetupCheck(flow: flow)
          case .install: SetupInstall(flow: flow)
          case .done: SetupDone(flow: flow)
          case .tools: ToolsView()
          case .terminal(let command): SetupTerminal(flow: flow, command: command)
          }
        }
    }
    .interactiveDismissDisabled(flow.isInstalling || flow.link != nil)
    // L'écran sous la feuille change quand le serveur est relié : ce n'est pas une fermeture.
    .onDisappear { if model.sheet != .setup { flow.close() } }
  }
}

private struct SetupMachines: View {
  @Environment(AppModel.self) private var model
  @Bindable var flow: SetupFlow
  @State private var typed = ""
  @State private var isRefused = false
  @State private var round = 0

  var body: some View {
    List {
      if !flow.isPhoneConnected {
        Section {
          VStack(alignment: .leading, spacing: 8) {
            Text(tr("Connectez Tailscale sur cet iPhone")).font(.headline)
            Text(tr("Merja joint le serveur par lui.")).foregroundStyle(Ink.soft)
            Button(tr("Ouvrir Tailscale")) { Task { await openTailscale() } }.buttonStyle(.bordered).controlSize(.large)
          }
        }
        .listRowBackground(Ink.card)
      }
      Section {
        ForEach(flow.list.machines) { machine in row(machine) }
        if flow.isSearching {
          HStack(spacing: 12) {
            ProgressView()
            Text(tr("Merja regarde votre Wi-Fi et Tailscale")).foregroundStyle(Ink.soft)
          }
          .accessibilityElement(children: .combine)
        } else {
          if flow.list.machines.isEmpty { Text(tr("Rien trouvé")).foregroundStyle(Ink.soft) }
          Button(tr("Chercher encore")) { round += 1 }.frame(minHeight: 44)
        }
      }
      .listRowBackground(Ink.card)
      Section {
        TextField(tr("Nom ou adresse IP"), text: $typed, prompt: .hint(tr("Nom ou adresse IP")))
          .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
          .submitLabel(.continue).onSubmit(submit)
          .onChange(of: typed) { isRefused = false }
          .frame(minHeight: 44)
          .accessibilityLabel(tr("Nom ou adresse IP"))
        Button(tr("Continuer"), action: submit).frame(minHeight: 44).disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
      } footer: {
        Note(isRefused ? tr("Cette adresse n’est pas lisible. Par exemple 192.168.1.20, mon-serveur ou ubuntu@mon-serveur:22.") : tr("Vous pouvez écrire utilisateur@adresse, ou ajouter :port."))
      }
      .listRowBackground(Ink.card)
      Section {
        NavigationLink(tr("Voir toutes mes machines Tailscale"), value: SetupPage.tailscaleKey)
      }
      .listRowBackground(Ink.card)
    }
    .page()
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle(tr("Quel serveur configurer ?")).toolbarTitleDisplayMode(.inline)
    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { model.sheet = nil } } }
    .task(id: round) { await flow.search() }
    .task { await flow.watchPhone() }
  }

  private func row(_ machine: Machine) -> some View {
    Button {
      guard var place = ServerPlace(machine.address) else { return }
      place.port = machine.port
      flow.choose(place, name: machine.name)
    } label: {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text(machine.name ?? machine.address).foregroundStyle(.primary)
          Text("\(machine.systemName), \(machine.isOnTailscale ? tr("sur Tailscale") : tr("sur le Wi-Fi"))").font(.caption).foregroundStyle(Ink.soft)
          if machine.name != nil { Text(machine.address).font(.caption.monospaced()).latin().foregroundStyle(Ink.soft) }
        }
        Spacer()
        Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(Ink.soft).accessibilityHidden(true)
      }
      .frame(minHeight: 44).contentShape(.rect)
    }
    .buttonStyle(.plain)
  }

  private func submit() {
    if let place = ServerPlace(typed) { flow.choose(place, name: nil) } else if !typed.isEmpty { isRefused = true }
  }
}

/// iOS ne donne pas la liste du réseau Tailscale : une clé en lecture seule la demande à Tailscale.
private struct SetupTailscaleKey: View {
  var flow: SetupFlow
  @Environment(\.openURL) private var openURL
  @State private var isAsking = false
  @State private var failure: Failure?
  @State private var isEmpty = false

  private static let console = URL(string: "https://login.tailscale.com/admin/settings/trust-credentials")

  var body: some View {
    List {
      Section {
        Text(tr("iOS ne laisse pas une app lire la liste de vos machines. Une clé en lecture seule permet à Merja de la demander à Tailscale."))
      }
      .listRowBackground(Ink.card)
      Section {
        Text(tr("1. Ouvrez la console Tailscale, à la page Trust credentials."))
        Text(tr("2. Créez un client OAuth."))
        Text(tr("3. Donnez-lui le seul droit Devices : Core, Read."))
        Text(tr("4. Copiez le secret, puis collez-le ici."))
        Button(tr("Ouvrir la console Tailscale")) { if let url = Self.console { openURL(url) } }.frame(minHeight: 44)
      }
      .listRowBackground(Ink.card)
      Section {
        if isAsking { ProgressView().frame(maxWidth: .infinity) } else {
          PasteButton(payloadType: String.self) { texts in
            guard let text = texts.first else { return }
            Task { @MainActor in await ask(text) }
          }
          .buttonBorderShape(.capsule).controlSize(.large).frame(maxWidth: .infinity)
        }
      } footer: { Note(tr("La clé sert une fois. Merja ne l’enregistre pas.")) }
      .listRowBackground(Color.clear)
      if isEmpty {
        Section { Text(tr("Tailscale ne connaît aucun serveur Linux sur votre réseau.")) }.listRowBackground(Ink.card)
      }
      if let failure { Section { FailureView(failure: failure) }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
    }
    .page()
    .navigationTitle(tr("Vos machines Tailscale")).toolbarTitleDisplayMode(.inline)
  }

  private func ask(_ key: String) async {
    (isAsking, failure, isEmpty) = (true, nil, false)
    defer { isAsking = false }
    switch await flow.addTailscaleMachines(key: key) {
    case .success(0): isEmpty = true
    case .success:
      Haptics.drop()
      if flow.path.last == .tailscaleKey { flow.path.removeLast() }
    case .failure(let refusal):
      Haptics.failure()
      failure = refusal
    }
  }
}
