import MerjaKit
import SwiftUI

/// Le modèle et la réflexion de l'IA d'une session à ouvrir. Sans rien à proposer, aucune section.
struct EffortPicker: View {
  @Binding var pick: LaunchPick
  var tool: String

  var body: some View {
    if let options = pick.options, !options.models.isEmpty || options.effort != nil {
      Section {
        if let effort = options.effort { levels(effort) }
        if !options.models.isEmpty { menu(options.models) }
      }
      .listRowBackground(Ink.card)
    }
  }

  private func menu(_ models: [ModelChoice]) -> some View {
    Picker(tr("Modèle"), selection: $pick.model) {
      Text(pick.usual.map { tr("Celui de l’outil (\($0))") } ?? tr("Celui de l’outil")).tag(String?.none)
      ForEach(models.filter { !$0.older }) { Text($0.name).tag(String?.some($0.id)) }
      // Celui d'une tâche déjà réglée, que l'outil ne propose plus.
      if let model = pick.model, !models.contains(where: { $0.id == model }) { Text(model).tag(String?.some(model)) }
      if models.contains(where: \.older) {
        Section(tr("Anciens modèles")) {
          ForEach(models.filter(\.older)) { Text($0.name).tag(String?.some($0.id)) }
        }
      }
    }
  }

  /// Une ligne à menu, comme l'outil et le modèle, et la raison dessous.
  @ViewBuilder private func levels(_ effort: LaunchEffort) -> some View {
    let selected = Binding<String?> { effort.selected(touched: pick.touched) } set: { level in
      Haptics.tick()
      pick.touched = level
    }
    VStack(alignment: .leading, spacing: 6) {
      Picker(Effort.title, selection: selected) {
        // Le niveau en cours peut manquer à la liste du modèle.
        if selected.wrappedValue == nil { Text(tr("Habituel")).tag(String?.none) }
        ForEach(effort.levels) { Text(Effort.name($0.id, step: $0.step)).tag(String?.some($0.id)) }
      }
      Text(effort.line(touched: pick.touched, tool: tool)).font(.footnote).foregroundStyle(Ink.soft).fixedSize(horizontal: false, vertical: true)
      if let advice = effort.offered(touched: pick.touched) {
        Button(tr("Prendre \(Effort.plainName(effort.levels.first { $0.id == advice.level }?.step) ?? advice.level)")) { pick.touched = advice.level }
          .buttonStyle(.borderless).frame(minHeight: 44, alignment: .leading)
      }
    }
  }
}

extension View {
  /// Relit les choix 400 ms après la dernière frappe. La réponse précédente reste à l'écran, et un échec
  /// ne gêne pas : l'outil appliquera son réglage.
  func readsLaunch(_ request: LaunchRequest?, into pick: Binding<LaunchPick>, store: ServerStore) -> some View {
    let wanted = store.can("sessions.advice") ? request : nil
    return task(id: wanted) {
      guard let wanted else { return }
      try? await Task.sleep(for: .milliseconds(400))
      guard !Task.isCancelled, let options = try? await store.api.launchOptions(wanted), !Task.isCancelled else { return }
      pick.wrappedValue.read(options, for: wanted)
    }
  }
}

/// La réflexion de l'IA d'une session ouverte : les niveaux de l'outil, celui en cours coché.
struct EffortSheet: View {
  @Environment(ServerStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  var session: Session
  @State private var effort: SessionEffort?
  @State private var failure: Failure?
  @State private var sending: String?
  /// Le niveau qui attend l'accord pour devenir aussi le réglage de l'outil.
  @State private var asking: String?

  var body: some View {
    NavigationStack {
      List {
        if let effort {
          Section {
            ForEach(effort.levels) { row($0, effort) }
          } footer: { if effort.cache == .lost { Note(Effort.cacheLost) } }
        } else if failure == nil {
          ProgressView().frame(maxWidth: .infinity).bare()
        }
        if let failure { Section { FailureView(failure: failure) }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
      }
      .page()
      .navigationTitle(Effort.title).toolbarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { dismiss() } } }
      .confirmationDialog(Effort.becomesDefault, isPresented: Binding { asking != nil } set: { if !$0 { asking = nil } }, titleVisibility: .visible, presenting: asking) { level in
        Button(tr("Changer")) { change(to: level, asDefault: true) }
        Button(tr("Annuler"), role: .cancel) {}
      }
    }
    .presentationDetents([.medium, .large])
    .task {
      do { effort = try await store.api.effort(session.id) }
      catch is CancellationError {} catch { failure = error as? Failure ?? .offline }
    }
  }

  private func row(_ level: EffortLevel, _ effort: SessionEffort) -> some View {
    let isOn = level.id == effort.current
    return Button {
      if isOn { dismiss() } else if effort.scope == .default { asking = level.id } else { change(to: level.id, asDefault: false) }
    } label: {
      HStack {
        Text(Effort.name(level.id, step: level.step))
        Spacer(minLength: 8)
        if sending == level.id { ProgressView() }
        else { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Ink.accent).opacity(isOn ? 1 : 0).accessibilityHidden(true) }
      }
      .frame(minHeight: 32).contentShape(.rect)
    }
    .buttonStyle(.plain)
    .disabled(sending != nil)
    .accessibilityAddTraits(isOn ? .isSelected : [])
    .rowCard()
  }

  private func change(to level: String, asDefault: Bool) {
    Task {
      (sending, failure) = (level, nil)
      defer { sending = nil }
      do {
        try await store.api.setEffort(session.id, to: level, asDefault: asDefault)
        await store.read(.sessions)
        Haptics.drop()
        dismiss()
      } catch {
        Haptics.failure()
        failure = error as? Failure ?? .offline
      }
    }
  }
}
