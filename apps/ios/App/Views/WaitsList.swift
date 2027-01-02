import MerjaKit
import SwiftUI

/// Ce que la session attend, une ligne par attente. Merja lui écrit quand c'est fait.
struct WaitsList: View {
  @Environment(AppModel.self) private var model
  var conversation: Conversation

  var body: some View {
    let waits = conversation.waits
    if !waits.isEmpty {
      // Au-delà de trois, la liste défile : la conversation reste visible.
      Group {
        if waits.count > 3 { ScrollView { rows(waits) }.frame(height: 154) } else { rows(waits) }
      }
      .padding(.vertical, 6)
      .glassEffect(.regular, in: .rect(cornerRadius: 24))
      .transition(.move(edge: .bottom).combined(with: .opacity))
      .accessibilityElement(children: .contain).accessibilityLabel(tr("Attentes"))
    }
  }

  private func rows(_ waits: [Wait]) -> some View {
    VStack(spacing: 0) {
      ForEach(waits) { wait in
        HStack(spacing: 10) {
          // Coupée au milieu : l'échéance reste lisible.
          Text(wait.sentence()).font(.subheadline).lineLimit(2).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
          Button {
            Haptics.tick()
            Task { await model.attempt { try await conversation.stopWaiting(wait) } }
          } label: {
            Text(tr("Ne plus attendre")).font(.footnote.weight(.semibold)).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
          }
          .accessibilityLabel(tr("Ne plus attendre"))
        }
        .padding(.horizontal, 18)
        .transition(.opacity)
      }
    }
  }
}
