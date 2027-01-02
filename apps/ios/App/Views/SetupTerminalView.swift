import MerjaKit
import SwiftUI

/// Le terminal du serveur, la commande écrite d'avance : l'utilisateur la lance et tape son mot de passe.
struct SetupTerminal: View {
  var flow: SetupFlow
  var command: String
  @Environment(\.openURL) private var openURL
  @State private var link: ShellLink?
  @AppStorage("terminalFont") private var fontSize = 12.0
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(spacing: 0) {
      // Aux très grandes tailles de texte, l'aide défile au lieu de chasser le terminal.
      if typeSize.isAccessibilitySize { ScrollView { help }.frame(height: 240) } else { help }
      if let link {
        TerminalCanvas(link: link, fontSize: fontSize).latin()
          .padding(.horizontal, 8).padding(.top, 4)
          .safeAreaBar(edge: .bottom, spacing: 0) { KeyBar(link: link).latin() }
          .background(SwiftUI.Color(uiColor: Ink.terminalBack))
      } else {
        Spacer()
      }
    }
    .background(Ink.page)
    .navigationTitle(tr("Terminal")).toolbarTitleDisplayMode(.inline)
    .task {
      let shell = link ?? ShellLink(flow.link, command: command)
      link = shell
      await shell.run()
    }
  }

  private var help: some View {
    VStack(alignment: .leading, spacing: 10) {
      switch link?.state {
      case .lost(let failure)?:
        FailureView(failure: failure)
      case .ended?:
        Text(tr("Le terminal est fermé. Revenez en arrière.")).font(.subheadline.weight(.semibold))
      default:
        Text(tr("La commande est écrite. Appuyez sur Entrée, puis tapez votre mot de passe du serveur s’il le demande. Rien ne s’affiche pendant la saisie. Revenez ensuite en arrière."))
          .font(.subheadline).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
      }
      if let page = link?.authPage { Button(tr("Ouvrir la page de Tailscale")) { openURL(page) }.listButton() }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 20).padding(.vertical, 12)
  }
}
