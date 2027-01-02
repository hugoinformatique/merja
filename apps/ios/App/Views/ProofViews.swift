import MerjaKit
import SwiftUI

private func symbol(_ proof: Proof) -> String {
  switch proof.state {
  case .passed: "checkmark"
  case .failed: "xmark.circle"
  default: "circle.dashed"
  }
}

private func shade(_ proof: Proof) -> Color { proof.state == .failed ? Ink.danger : Ink.soft }

/// La ligne sous la dernière réponse. Au toucher : le détail.
struct ProofLine: View {
  var conversation: Conversation
  @State private var isOpen = false

  var body: some View {
    Button { isOpen = true } label: {
      line.font(.footnote).multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(ProofWords.spoken(conversation.proofs))
    .accessibilityHint(tr("Affiche le détail"))
    .sheet(isPresented: $isOpen) { ProofSheet(conversation: conversation) }
  }

  private var line: Text {
    conversation.proofs.enumerated().reduce(Text(verbatim: "")) { line, item in
      let part = Text("\(Image(systemName: symbol(item.element)))\u{a0}\(ProofWords.words(item.element))").foregroundStyle(shade(item.element))
      return item.offset == 0 ? part : Text("\(line)\(Text(verbatim: "  ·  ").foregroundStyle(Ink.soft))\(part)")
    }
  }
}

private struct ProofSheet: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  var conversation: Conversation
  @State private var isSending = false

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          ForEach(Array(conversation.proofs.enumerated()), id: \.offset) { _, proof in row(proof) }
          if ProofWords.runnable(conversation.proofs) {
            Button { run() } label: {
              Group { if isSending { ProgressView() } else { Text(ProofWords.run) } }.frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).controlSize(.large).disabled(isSending)
          }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(Ink.page)
      .navigationTitle(ProofWords.title).toolbarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { dismiss() } } }
    }
    .presentationDetents([.medium, .large])
  }

  private func row(_ proof: Proof) -> some View {
    let facts = [proof.atMs.map { Format.moment(ms: $0) }, ProofWords.counts(proof)].compactMap { $0 }
    return HStack(alignment: .firstTextBaseline, spacing: 10) {
      Image(systemName: symbol(proof)).foregroundStyle(shade(proof)).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(ProofWords.words(proof)).font(.headline).foregroundStyle(proof.state == .failed ? Ink.danger : .primary)
        if let note = ProofWords.note(proof) { Text(note).font(.subheadline).foregroundStyle(Ink.soft) }
        if let label = proof.label { Text(label).font(.footnote.monospaced()).latin().textSelection(.enabled) }
        if !facts.isEmpty { Text(facts.joined(separator: " · ")).font(.footnote).foregroundStyle(Ink.soft) }
      }
    }
    .accessibilityElement(children: .combine)
  }

  private func run() {
    Task {
      isSending = true
      // La demande apparaît ensuite dans « À la suite ».
      if await model.attempt({ try await conversation.runChecks() }) != nil { dismiss() }
      isSending = false
    }
  }
}
