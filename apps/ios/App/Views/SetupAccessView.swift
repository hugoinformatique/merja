import MerjaKit
import MerjaSSH
import SwiftUI

/// Qui entre sur le serveur, et avec quoi. Le mot de passe ne quitte cet écran que pour la connexion.
struct SetupAccess: View {
  @Bindable var flow: SetupFlow
  @Environment(\.openURL) private var openURL
  @State private var password = ""
  @State private var prefersKey = false

  private var methods: SSHMethods { flow.probe?.methods ?? [] }
  private var isOpen: Bool { flow.probe?.open == true }
  private var usesKey: Bool { methods.contains(.publicKey) && (!methods.contains(.password) || prefersKey) }
  private var isBlocked: Bool { flow.accessFailure?.code == "ssh_host_key_changed" }

  /// Seul le premier relevé se rejoue ici : une connexion ratée se relance avec son bouton.
  private var retry: (() async -> Void)? {
    guard flow.probe == nil, !isBlocked else { return nil }
    return { await flow.look() }
  }

  var body: some View {
    List {
      if flow.isProbing {
        Section {
          HStack(spacing: 12) {
            ProgressView()
            Text("Connexion au serveur")
          }
          .accessibilityElement(children: .combine)
        }
        .listRowBackground(Ink.card)
      }
      if let failure = flow.accessFailure {
        Section {
          // Une identité qui change ne se réessaie pas.
          FailureView(failure: failure, retry: retry)
          if let detail = failure.detail, let page = TailscaleLogin.page(in: detail) {
            Button("Ouvrir la page de Tailscale") { openURL(page) }.listButton()
          }
        }
        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
      }
      if !isBlocked {
        Section {
          TextField("Utilisateur", text: $flow.user, prompt: .hint("root, ubuntu, debian…"))
            .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
            .frame(minHeight: 44).accessibilityLabel("Utilisateur")
        }
        .listRowBackground(Ink.card)
        if flow.probe != nil { secret }
      }
      if let fingerprint = flow.probe?.fingerprint {
        Section {
          Text(fingerprint).font(.caption.monospaced()).foregroundStyle(Ink.soft).textSelection(.enabled)
            .accessibilityLabel("Empreinte du serveur \(fingerprint)")
        } footer: { Note("À comparer avec celle de votre hébergeur s’il la donne.") }
        .listRowBackground(Ink.card)
      }
    }
    .page()
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle(flow.name).toolbarTitleDisplayMode(.inline)
    .task { if flow.probe == nil { await flow.look() } }
    .onDisappear { password = "" }
  }

  @ViewBuilder private var secret: some View {
    if !isOpen, methods.contains(.password), methods.contains(.publicKey) {
      Section {
        Picker("Se connecter avec", selection: $prefersKey) {
          Text("Mot de passe").tag(false)
          Text("Clé").tag(true)
        }
        .pickerStyle(.segmented)
      }
      .listRowBackground(Color.clear)
    }
    if !isOpen, usesKey, let key = flow.key {
      Section {
        Text(key.publicLine).font(.caption.monospaced()).textSelection(.enabled).accessibilityLabel("Clé publique de cet iPhone")
        CopyRow(text: key.publicLine, label: "Copier la clé")
      } header: { SectionTitle("Clé de cet iPhone") } footer: {
        Note("Collez-la dans le panneau de votre hébergeur à la création du serveur. Ou ajoutez-la au fichier ~/.ssh/authorized_keys.")
      }
      .listRowBackground(Ink.card)
    } else if !isOpen, methods.contains(.password) {
      Section {
        SecureField("Mot de passe", text: $password, prompt: .hint("Mot de passe"))
          .textContentType(.password).frame(minHeight: 44).accessibilityLabel("Mot de passe")
          .submitLabel(.go).onSubmit(connect)
      } footer: { Note("Merja ne l’enregistre pas.") }
      .listRowBackground(Ink.card)
    }
    if isOpen || !methods.isEmpty {
      Section {
        Button(action: connect) {
          if flow.isOpening { ProgressView().frame(maxWidth: .infinity) } else {
            Text(isOpen ? "Continuer" : usesKey ? "La clé est ajoutée" : "Se connecter").frame(maxWidth: .infinity)
          }
        }
        .listButton().disabled(!isReady)
      }
      .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
    } else {
      Section { FailureView(failure: Failure("ssh_no_method")) }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
    }
  }

  private var isReady: Bool {
    !flow.isOpening && !flow.user.isEmpty && (isOpen || (usesKey ? flow.key != nil : !password.isEmpty))
  }

  private func connect() {
    guard isReady else { return }
    let typed = password
    Task {
      await flow.open(password: typed, usesKey: usesKey)
      // Ouverte, la connexion n'a plus besoin du mot de passe.
      if flow.link != nil { password = "" }
    }
  }
}
