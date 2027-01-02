import MerjaKit
import SwiftUI

/// Ce que pèse une session avant tout travail, et ce qu'on peut lui retirer.
struct WeightView: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  var project: String
  @State private var picked: Weighed?
  @State private var weight: Weight?
  @State private var failure: Failure?
  @State private var isBusy = false

  private var choices: [Weighed] { Weighed.all(store.accounts?.accounts ?? [], store.assistants ?? []) }
  private var choice: Weighed? {
    if let picked, choices.contains(picked) { return picked }
    let path = store.projects?.first { $0.id == project }?.path
    return Weighed.usual(choices, (store.sessions ?? []).filter { session in path.map { session.belongs(to: $0) } ?? false })
  }
  private var isMeasuring: Bool { weight?.state == .measuring }

  var body: some View {
    List {
      if choices.count > 1, let choice {
        Section {
          Picker(tr("Outil"), selection: Binding { choice } set: { picked = $0 }) { ForEach(choices) { Text($0.name).tag($0) } }.pickerStyle(.menu).rowCard()
        }
      }
      Loaded(value: weight, failure: failure, retry: read) { weight in
        Section { Summary(weight: weight, name: choice?.name ?? "", isBusy: isBusy || isMeasuring) { measure() }.rowCard() }
        if let sessions = weight.sessions, !weight.unused.isEmpty {
          Section {
            ForEach(weight.unused.prefix(3), id: \.item.name) { found in
              VStack(alignment: .leading, spacing: 8) {
                Text(WeightWords.neverUsed(found.item, sessions)).font(.subheadline)
                Button(tr("Couper ici")) { cut(found.kind, found.item, off: true) }.buttonStyle(.bordered).tint(Ink.accent)
              }
              .padding(.vertical, 4).rowCard()
            }
          }
        }
        let most = weight.shown.compactMap { $0.amount?.tokens }.max() ?? 1
        Section {
          ForEach(weight.shown, id: \.kind) { part in
            if part.items.isEmpty { PartRow(part: part, most: most).rowCard() } else {
              DisclosureGroup { ItemRows(part: part, sessions: weight.sessions) { cut(part.kind, $0, off: $1) } } label: { PartRow(part: part, most: most) }.rowCard()
            }
          }
        } footer: {
          if weight.shown.contains(where: { $0.items.contains { $0.canCut } }) { Text(WeightWords.scope) }
        }
      }
    }
    .listStyle(.insetGrouped).page()
    .navigationTitle(WeightWords.title).toolbarTitleDisplayMode(.inline)
    .refreshable { await read() }
    .task(id: choice) {
      (weight, failure) = (nil, nil)
      await read()
    }
    .task(id: isMeasuring) {
      while isMeasuring, !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        await read()
      }
    }
  }

  private func read() async {
    guard let choice else { return }
    do {
      let next = try await store.api.weight(project, choice)
      guard choice == self.choice, !isBusy else { return }
      (weight, failure) = (next, nil)
    } catch is CancellationError { return } catch { failure = error as? Failure ?? .offline }
  }

  private func measure() {
    guard let choice else { return }
    act { try await store.api.measure(project, choice) }
  }

  private func cut(_ kind: WeightKind, _ item: WeightItem, off: Bool) {
    guard let cuts = weight?.cuts(kind, item.name, off: off) else { return }
    act { try await store.api.cut(project, cuts) }
  }

  private func act(_ action: @escaping () async throws -> Weight) {
    guard !isBusy else { return }
    isBusy = true
    Task {
      if let next = await model.attempt(action) { weight = next }
      isBusy = false
    }
  }
}

private struct Summary: View {
  var weight: Weight
  var name: String
  var isBusy: Bool
  var measure: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let total = weight.total, !isBusy {
        VStack(alignment: .leading, spacing: 3) {
          Text(WeightWords.total(total)).font(.headline)
          Text(WeightWords.facts(weight)).font(.footnote).foregroundStyle(Ink.soft)
        }
      } else if !isBusy { Text(WeightWords.missing(weight, name)).font(.subheadline).foregroundStyle(Ink.soft) }
      Button(action: measure) {
        HStack(spacing: 8) {
          if isBusy { ProgressView() }
          Text(isBusy ? tr("Mesure en cours") : weight.measuredAtMs == nil ? tr("Mesurer") : tr("Mesurer de nouveau"))
        }
        .frame(maxWidth: .infinity)
      }
      .buttonStyle(.bordered).controlSize(.large).disabled(isBusy)
    }
    .padding(.vertical, 6)
  }
}

private struct PartRow: View {
  var part: WeightPart
  var most: Int

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 1) {
          Text(WeightWords.kind(part.kind)).font(.body)
          if let count = WeightWords.count(part) { Text(count).font(.footnote).foregroundStyle(Ink.soft) }
        }
        Spacer()
        Text(WeightWords.amount(part.amount)).font(.subheadline.weight(.semibold)).monospacedDigit()
      }
      GeometryReader { box in
        Capsule().fill(Ink.sunken).overlay(alignment: .leading) {
          Capsule().fill(Ink.water.gradient).frame(width: max(8, box.size.width * Double(part.amount?.tokens ?? 0) / Double(max(most, 1))))
        }
      }
      .frame(height: 8)
    }
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

private struct ItemRows: View {
  var part: WeightPart
  var sessions: Int?
  var cut: (WeightItem, Bool) -> Void
  @State private var showsAll = false

  /// Ce qui est coupé reste en vue : c'est là qu'on le rétablit.
  private var listed: [WeightItem] { showsAll ? part.items : part.items.enumerated().filter { $0.offset < 8 || $0.element.off }.map(\.element) }

  var body: some View {
    ForEach(listed, id: \.key) { item in
      if item.canCut || item.off {
        Toggle(isOn: Binding { !item.off } set: { cut(item, !$0) }) { label(item) }.tint(Ink.action)
      } else { label(item) }
    }
    if listed.count < part.items.count { Button(tr("Voir les \(part.items.count - listed.count) autres")) { showsAll = true } }
  }

  private func label(_ item: WeightItem) -> some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: 1) {
        Text(item.name).font(.subheadline).foregroundStyle(item.off ? Ink.soft : Color.primary)
        if let note = WeightWords.note(item, sessions, in: part.kind) { Text(note).font(.caption).foregroundStyle(Ink.soft).lineLimit(1).truncationMode(.head) }
      }
      Spacer()
      Text(WeightWords.amount(item.amount)).font(.footnote).foregroundStyle(Ink.soft).monospacedDigit()
    }
  }
}
