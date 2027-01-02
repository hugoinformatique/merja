import MerjaKit
import UIKit

/// L'accord donné, ou non, avant qu'une dictée parte vers un service. Demandé une fois par service et par serveur, au
/// moment où l'enregistrement va partir ; il se retire dans Réglages, Dictée.
enum VoicePermission {
  private static func key(_ server: Server) -> String { "voiceConsent.\(server.id)" }

  static func kept(_ server: Server) -> VoiceConsent? {
    Vault.shared.data(forKey: key(server)).flatMap { try? JSONDecoder().decode(VoiceConsent.self, from: $0) }
  }

  static func keep(_ isGiven: Bool, for voice: Voice, _ server: Server) {
    guard let place = voice.listener else { return }
    Vault.shared.set(try? JSONEncoder().encode(VoiceConsent(place: place, isGiven: isGiven)), forKey: key(server))
  }

  static func forget(_ server: Server) { Vault.shared.removeObject(forKey: key(server)) }

  /// Sans réponse possible, rien ne part et la question reviendra.
  static func allows(_ voice: Voice, _ server: Server) async -> Bool {
    if let answer = VoiceConsent.answer(kept(server), for: voice) { return answer }
    guard let place = voice.listener, let answer = await ask(place) else { return false }
    keep(answer, for: voice, server)
    return answer
  }

  /// Par-dessus tout ce qui est affiché : une dictée se fait aussi depuis une feuille ou une annotation.
  private static func ask(_ place: String) async -> Bool? {
    guard let top = await top() else { return nil }
    return await withCheckedContinuation { waiting in
      let alert = UIAlertController(
        title: tr("Envoyer votre voix à \(place) ?"),
        message: tr("L’enregistrement passe par votre serveur, puis \(place) le transcrit selon ses propres règles. Sinon, l’iPhone transcrit seul et rien ne part. Vous pourrez changer d’avis dans Réglages, Dictée."),
        preferredStyle: .alert)
      alert.addAction(UIAlertAction(title: tr("Envoyer à \(place)"), style: .default) { _ in waiting.resume(returning: true) })
      alert.addAction(UIAlertAction(title: tr("Transcrire sur l’iPhone"), style: .cancel) { _ in waiting.resume(returning: false) })
      top.present(alert, animated: true)
      // Refusée par iOS, la question n'aura jamais de réponse.
      if alert.presentingViewController == nil { waiting.resume(returning: nil) }
    }
  }

  /// L'écran du dessus, une fois posé : iOS ignore une question affichée pendant une transition.
  private static func top() async -> UIViewController? {
    for _ in 0..<40 {
      let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
      var top = scene?.keyWindow?.rootViewController
      while let next = top?.presentedViewController { top = next }
      if let top, !(top is UIAlertController), !top.isBeingPresented, !top.isBeingDismissed, top.viewIfLoaded?.window != nil { return top }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return nil
  }
}

/// Les pages publiques de Merja, que l'App Store demande aussi dans l'app.
enum MerjaPage {
  static let privacy = URL(string: "https://merja.app/confidentialite/")!
  static let terms = URL(string: "https://merja.app/conditions/")!
  static let help = URL(string: "https://merja.app/aide/")!

  /// Lu avant de relier un serveur : c'est le bouton de liaison qui vaut accord.
  static let notice = tr("Ce que vous écrivez, dictez ou joignez va sur ce serveur, puis à l’éditeur de l’outil IA que vous y utilisez, comme Anthropic ou OpenAI. En reliant ce serveur, vous acceptez cet envoi et les [conditions d’utilisation](\(terms.absoluteString)). Tout est détaillé dans la [politique de confidentialité](\(privacy.absoluteString)).")
}
