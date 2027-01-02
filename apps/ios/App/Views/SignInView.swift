import MerjaKit
import SwiftUI

/// Une connexion à mener dans un vrai terminal du serveur.
struct SignInRequest: Identifiable {
  let id = UUID()
  var door: SignIn
  var title: String
  var help: String
  /// Le compte tel qu'il était : une connexion renouvelée se voit à sa nouvelle échéance.
  var former: Account?

  static func account(_ account: Account) -> Self {
    .init(
      door: .account(account.id), title: account.shownName,
      help: account.tool == .codex ? tr("Copiez le code, puis collez-le dans la page qui s’ouvre.") : tr("Autorisez l’accès dans la page. Copiez le code qu’elle affiche, revenez ici et collez-le."), former: account)
  }
  static var github: Self { .init(door: .github, title: "GitHub", help: tr("Copiez le code, puis collez-le dans la page qui s’ouvre.")) }
  static func mcp(_ server: McpHealth) -> Self {
    .init(
      door: .mcp(account: server.accountId, name: server.name), title: server.name,
      help: tr("Autorisez l’accès dans la page. Copiez ensuite l’adresse de la page obtenue, même si elle affiche une erreur, et collez-la ici."))
  }
  static var needs: Self { .init(door: .needs, title: tr("Préparer le serveur"), help: tr("Tapez votre mot de passe du serveur, puis retour. Rien ne s’affiche pendant la saisie, et Merja ne l’enregistre pas.")) }
}

extension View {
  /// `then` : une fois le terminal refermé, que la connexion ait abouti ou non.
  func signIn(_ request: Binding<SignInRequest?>, store: ServerStore, then settled: @escaping () async -> Void) -> some View {
    sheet(item: request) { request in
      SignInView(request: request, settled: settled).environment(store).tint(Ink.accent)
    }
  }
}

/// L'adresse et le code que l'outil affiche deviennent des boutons. Merja les lit à l'écran et n'en garde rien.
private struct SignInView: View {
  @Environment(ServerStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  var request: SignInRequest
  var settled: () async -> Void
  @State private var session: Session?
  @State private var link: TerminalLink?
  @State private var failure: Failure?
  @State private var page: URL?
  @State private var code: String?
  /// `gh` attend Entrée avant de guetter la réponse de GitHub.
  @State private var waitsForReturn = false
  @State private var hasPasted = false
  @State private var isDone = false

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        guide.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 16)
        if let session, let link { TerminalScreen(session: session, given: link) } else if failure == nil { ProgressView().controlSize(.large).frame(maxHeight: .infinity) } else { Spacer() }
      }
      .frame(maxWidth: .infinity)
      .background(Ink.page)
      .navigationTitle(request.title).toolbarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { dismiss() } } }
    }
    // Un glissement de trop ferait tout recommencer.
    .interactiveDismissDisabled(session != nil && !isDone)
    .task { await start() }
    .task(id: session?.id) { await watchScreen() }
    .task(id: session?.id) { await watchDoor() }
    .onDisappear {
      let (api, opened, settled) = (store.api, self.session, self.settled)
      Task {
        if let opened { try? await api.close(opened.id) }
        await settled()
      }
    }
  }

  @ViewBuilder private var guide: some View {
    if let failure { FailureView(failure: failure) { await start() } } else if isDone {
      VStack(alignment: .leading, spacing: 14) {
        Label(request.door == .needs ? tr("Le serveur est complet") : tr("Connexion réussie"), systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Ink.ok)
        Button { dismiss() } label: { Text(tr("Terminer", sense: "c'est fini")).frame(maxWidth: .infinity) }.listButton()
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    } else {
      VStack(alignment: .leading, spacing: 14) {
        Text(request.help).font(.subheadline).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
        if let code { Text(code).font(.title2.monospaced().weight(.semibold)).latin().textSelection(.enabled).accessibilityLabel(tr("Code \(code)")) }
        if request.door != .needs { actions }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var actions: some View {
    HStack(spacing: 10) {
      Button(action: openPage) { Text(code == nil ? tr("Ouvrir la page") : tr("Copier le code et ouvrir la page")).frame(maxWidth: .infinity) }
        .listButton().disabled(address == nil)
      if code == nil {
        if hasPasted {
          Button(tr("Valider")) {
            link?.type([13])
            hasPasted = false
          }
          .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
        } else {
          // Le bouton d'iOS lit le presse-papiers sans demander d'autorisation.
          PasteButton(payloadType: String.self) { texts in
            guard let text = texts.first?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
            link?.paste(text)
            hasPasted = true
          }
          .buttonBorderShape(.capsule).controlSize(.large).disabled(page == nil)
        }
      }
    }
  }

  /// `gh` n'écrit pas toujours l'adresse en entier.
  private var address: URL? { request.door == .github ? (code == nil ? nil : URL(string: "https://github.com/login/device")) : page }

  private func openPage() {
    guard let address else { return }
    if let code { UIPasteboard.general.string = code }
    if waitsForReturn { link?.type([13]) }
    openURL(address)
  }

  private func start() async {
    guard session == nil else { return }
    failure = nil
    do {
      let made = try await store.api.signIn(request.door)
      (session, link) = (made, TerminalLink(made.id, api: store.api))
    } catch is CancellationError {} catch { failure = error as? Failure ?? .offline }
  }

  private func watchScreen() async {
    guard let session, request.door != .needs else { return }
    while !Task.isCancelled, !isDone {
      if let screen = try? await store.api.screen(session.id) {
        let (found, seen) = (ScreenLink.last(in: screen), ScreenLink.code(in: screen.text))
        withAnimation(.snappy) {
          if let found { page = found }
          if let seen { code = seen }
        }
        waitsForReturn = screen.text.contains("Press Enter")
      }
      try? await Task.sleep(for: .milliseconds(1200))
    }
  }

  private func watchDoor() async {
    guard session != nil else { return }
    while !Task.isCancelled, !isDone {
      try? await Task.sleep(for: .seconds(3))
      if (try? await store.api.isSettled(request.door, former: request.former)) == true {
        withAnimation { isDone = true }
        Haptics.drop()
      }
    }
  }
}
