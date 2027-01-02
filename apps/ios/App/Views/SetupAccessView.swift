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
            Text(tr("Connexion au serveur"))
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
            Button(tr("Ouvrir la page de Tailscale")) { openURL(page) }.listButton()
          }
        }
        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
      }
      if !isBlocked {
        Section {
          // Pas de `textContentType(.username)` : iOS proposerait de garder ce couple dans ses mots de passe.
          // Pas de `LabeledContent` non plus : VoiceOver lirait le nom du champ deux fois.
          HStack {
            Text(tr("Utilisateur")).accessibilityHidden(true)
            TextField(tr("Utilisateur"), text: $flow.user, prompt: .hint(tr("root, ubuntu…")))
              .textInputAutocapitalization(.never).autocorrectionDisabled()
              .multilineTextAlignment(.trailing).accessibilityLabel(tr("Utilisateur"))
          }
          .frame(minHeight: 44)
        }
        .listRowBackground(Ink.card)
        if flow.probe != nil { secret }
      }
      if let fingerprint = flow.probe?.fingerprint {
        Section {
          VStack(alignment: .leading, spacing: 4) {
            Text(tr("Empreinte du serveur"))
            Text(fingerprint).font(.caption.monospaced()).latin().foregroundStyle(Ink.soft).textSelection(.enabled)
          }
          .accessibilityElement(children: .combine)
        } footer: { Note(tr("À comparer avec celle de votre hébergeur s’il la donne.")) }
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
        Picker(tr("Se connecter avec"), selection: $prefersKey) {
          Text(tr("Mot de passe")).tag(false)
          Text(tr("Clé")).tag(true)
        }
        .pickerStyle(.segmented)
      }
      .listRowBackground(Color.clear)
    }
    if !isOpen, usesKey, let key = flow.key {
      Section {
        Text(key.publicLine).font(.caption.monospaced()).latin().textSelection(.enabled).accessibilityLabel(tr("Clé publique de cet iPhone"))
        CopyRow(text: key.publicLine, label: tr("Copier la clé"))
      } header: { SectionTitle(tr("Clé de cet iPhone")) } footer: {
        Note(tr("Collez-la dans le panneau de votre hébergeur à la création du serveur. Ou ajoutez-la au fichier ~/.ssh/authorized_keys."))
      }
      .listRowBackground(Ink.card)
    } else if !isOpen, methods.contains(.password) {
      Section {
        HStack {
          Text(tr("Mot de passe")).accessibilityHidden(true)
          SecureField(tr("Mot de passe"), text: $password, prompt: .hint(tr("celui du serveur")))
            .textContentType(.password).multilineTextAlignment(.trailing).accessibilityLabel(tr("Mot de passe"))
            .submitLabel(.go).onSubmit(connect)
        }
        .frame(minHeight: 44)
      } footer: { Note(tr("Merja ne l’enregistre pas.")) }
      .listRowBackground(Ink.card)
    }
    if isOpen || !methods.isEmpty {
      Section {
        Button(action: connect) {
          if flow.isOpening { ProgressView().frame(maxWidth: .infinity) } else {
            Text(isOpen ? tr("Continuer") : usesKey ? tr("La clé est ajoutée") : tr("Se connecter")).frame(maxWidth: .infinity)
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
    let (typed, usesKey) = (password, self.usesKey)
    // Vidé tout de suite : iOS propose de garder un mot de passe resté dans un champ que l'on quitte, même refusé.
    password = ""
    Task {
      await flow.open(password: typed, usesKey: usesKey)
      // Une coupure n'est pas un refus : ne pas le faire retaper. Jamais pour un serveur dont l'identité a changé.
      if flow.link == nil, !isBlocked, flow.accessFailure?.code != "ssh_password_refused" { password = typed }
    }
  }
}
