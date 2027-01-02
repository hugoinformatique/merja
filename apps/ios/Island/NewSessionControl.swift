import AppIntents
import MerjaKit
import SwiftUI
import WidgetKit

/// Un bouton pour le centre de contrôle, l'écran verrouillé ou le bouton Action.
struct NewSessionControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "new-session") {
      ControlWidgetButton(action: StartSessionIntent()) { Label(tr("Nouvelle session"), image: "merja.drops") }
    }
    .displayName("Nouvelle session") // fr : lu par iOS, traduit dans Localizable.xcstrings
    .description("Confie une tâche à un agent.") // fr : lu par iOS, traduit dans Localizable.xcstrings
  }
}
