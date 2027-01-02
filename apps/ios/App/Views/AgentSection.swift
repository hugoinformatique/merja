import MerjaKit
import SwiftUI

/// L'agent du serveur, mis à jour sans Mac : il va chercher la version publiée, vérifie sa signature, redémarre, et revient
/// seul à l'ancienne si la nouvelle ne tient pas.
struct AgentSection: View {
  @Environment(ServerStore.self) private var store
  var health: Health
  @State private var asking: AgentChange?

  private var desk: AgentDesk { store.desk }
  private var canFetch: Bool { store.can("agent.release") }
  private var canGoBack: Bool { store.can("agent.rollback") }

  var body: some View {
    Section {
      LabeledContent(tr("Version"), value: health.version)
      if let doing = desk.doing {
        HStack(spacing: 12) {
          ProgressView()
          VStack(alignment: .leading, spacing: 2) {
            Text(doing.doing)
            Text(tr("Vos sessions continuent. L’agent se tait quelques secondes.")).font(.subheadline).foregroundStyle(Ink.soft)
          }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
      } else {
        if let outcome = desk.outcome { said(outcome) }
        if let failure = desk.failure { FailureView(failure: failure) }
        if let version = desk.available {
          Button { asking = .install(version) } label: { Text(tr("Installer la version \(version)")).frame(maxWidth: .infinity) }
            .listButton().padding(.vertical, 4)
        }
        if canGoBack, let previous = desk.versions?.previous?.version {
          Button(tr("Revenir à la version \(previous)")) { asking = .goBack(previous) }
        }
      }
    } header: { SectionTitle(tr("Agent Merja")) } footer: { if desk.doing == nil, let footer { Note(footer) } }
    .listRowBackground(Ink.card)
    .task { await desk.look(canFetch: canFetch, canGoBack: canGoBack) }
    .confirmationDialog(title, isPresented: Binding { asking != nil } set: { if !$0 { asking = nil } }, titleVisibility: .visible, presenting: asking) { change in
      Button(change.isInstall ? tr("Installer") : tr("Revenir")) {
        desk.carry(change) {
          await store.read(.health)
          await desk.look(canFetch: canFetch, canGoBack: canGoBack, always: true)
        }
      }
      Button(tr("Annuler"), role: .cancel) {}
    } message: { _ in
      Text(tr("L’agent redémarre en quelques secondes et vos sessions continuent. S’il ne repart pas bien, la version actuelle revient seule."))
    }
  }

  private var title: String { asking.map { $0.isInstall ? tr("Installer la version \($0.version) ?") : tr("Revenir à la version \($0.version) ?") } ?? "" }

  private var footer: String? {
    if !canFetch { return tr("Cet agent ne sait pas encore se mettre à jour seul. Mettez-le à jour une dernière fois depuis l’app Mac : ensuite, ce téléphone suffira.") }
    guard desk.hasLooked, desk.available == nil else { return nil }
    return desk.release?.updateAvailable == false ? tr("À jour.") : tr("La dernière version publiée n’a pas pu être lue. Le serveur a besoin d’Internet.")
  }

  @ViewBuilder private func said(_ outcome: AgentOutcome) -> some View {
    switch outcome {
    case .done(let version): Label(tr("La version \(version) est en service"), systemImage: "checkmark.circle.fill").foregroundStyle(Ink.ok)
    case .restored(let reason): trouble(tr("La version choisie n’a pas tenu, l’ancienne est revenue"), reason)
    case .failed(let reason): trouble(tr("La mise à jour a échoué"), reason)
    }
  }

  private func trouble(_ title: String, _ reason: String?) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).foregroundStyle(Ink.danger)
      if let reason { Text(reason).font(.footnote.monospaced()).latin().foregroundStyle(Ink.soft).textSelection(.enabled) }
    }
  }
}
