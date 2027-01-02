import MerjaKit
import SwiftUI

extension VoiceService {
  var label: String {
    switch self {
    case .openai: "OpenAI"
    case .groq: "Groq"
    case .wispr: "Wispr Flow"
    case .own: tr("Mon serveur")
    case .unknown: tr("Autre service")
    }
  }

  /// Où créer une clé. Wispr Flow n'en ouvre pas à tout le monde.
  fileprivate var keys: URL? {
    switch self {
    case .openai: URL(string: "https://platform.openai.com/api-keys")
    case .groq: URL(string: "https://console.groq.com/keys")
    case .wispr, .own, .unknown: nil
    }
  }
}

/// Choix du service qui transcrit la voix, partagé avec l'app Mac. Il est essayé avant d'être enregistré.
struct VoiceView: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @State private var status: VoiceStatus?
  @State private var failure: Failure?
  @State private var service: VoiceService?
  @State private var url = ""
  @State private var key = ""
  @State private var name = ""
  @State private var language = Tongue.current.rawValue
  @State private var isWorking = false
  /// L'accord de cet iPhone pour le service enregistré.
  @State private var isAllowed = false

  private static let languages = ["fr", "en", "ar", "es", "de", "it", "pt", "nl"]
  private var isKept: Bool { status?.voice?.service == service && status?.voice?.hasKey == true }
  private var isReady: Bool {
    switch service {
    case nil: status?.voice != nil
    case .own: !url.trimmingCharacters(in: .whitespaces).isEmpty
    default: isKept || !key.isEmpty
    }
  }

  var body: some View {
    List {
      Loaded(value: status, failure: failure, retry: read) { _ in
        Section {
          Picker(tr("Transcription"), selection: $service) {
            Text(tr("Cet iPhone")).tag(VoiceService?.none)
            ForEach([VoiceService.openai, .groq, .wispr, .own], id: \.self) { Text($0.label).tag(Optional($0)) }
          }
          .pickerStyle(.inline).labelsHidden()
        } footer: { Note(explanation) }.listRowBackground(Ink.card)

        if let service {
          Section {
            if service == .own {
              TextField(tr("Adresse"), text: $url, prompt: .hint("http://127.0.0.1:8080")).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
              TextField(tr("Modèle"), text: $name, prompt: .hint(tr("Modèle (facultatif)"))).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            SecureField(tr("Clé d’API"), text: $key, prompt: .hint(isKept ? tr("Clé déjà enregistrée") : service == .own ? tr("Clé (facultative)") : tr("Clé d’API")))
            if let page = service.keys, !isKept { Link(tr("Créer une clé chez \(service.label)"), destination: page) }
            Picker(tr("Langue parlée"), selection: $language) {
              Text(tr("Reconnue seule")).tag("")
              ForEach(Self.languages + (Self.languages.contains(language) || language.isEmpty ? [] : [language]), id: \.self) { code in
                Text(Tongue.current.locale.localizedString(forLanguageCode: code)?.capitalized ?? code).tag(code)
              }
            }
          } footer: { Note(hint(service)) }.listRowBackground(Ink.card)
        }
        Section {
          Button { save() } label: { if isWorking { ProgressView() } else { Text(service == nil ? tr("Enregistrer") : tr("Essayer et enregistrer")) } }
            .disabled(isWorking || !isReady)
        }.listRowBackground(Ink.card)
        if let voice = status?.voice, let place = voice.listener {
          Section {
            // Par un geste seulement : changer de service remet l'interrupteur à zéro, ce n'est pas un refus.
            Toggle(tr("Envoyer ma voix à \(place)"), isOn: Binding { isAllowed } set: { VoicePermission.keep($0, for: voice, store.server); isAllowed = $0 }).tint(Ink.action)
          } footer: { Note(tr("Pour cet iPhone seulement. Sans cet accord, il transcrit seul et rien ne part.")) }.listRowBackground(Ink.card)
        }
      }
    }
    .page().navigationTitle(tr("Dictée")).toolbarTitleDisplayMode(.inline)
    .onChange(of: service) { key = "" }
    .task { await read() }
  }

  private var explanation: String {
    switch service {
    case nil: tr("Votre iPhone transcrit seul, sans rien envoyer. L’app Mac, elle, a besoin d’un service.")
    case .own: tr("Votre voix ne va qu’à cette adresse. Convient à whisper.cpp, faster-whisper, LocalAI et à tout service compatible avec l’API d’OpenAI.")
    default: tr("Votre voix passe par votre serveur, puis part vers ce service, qui la transcrit et facture l’usage à votre compte. Merja ne garde pas l’enregistrement.")
    }
  }

  private func hint(_ service: VoiceService) -> String {
    switch service {
    case .own: tr("L’adresse est vue depuis votre serveur. S’il transcrit lui-même : http://127.0.0.1:8080.")
    case .wispr: tr("Wispr Flow accorde ses clés d’API sur demande. L’abonnement à son app n’en donne pas.")
    default: tr("La clé reste sur votre serveur et ne se relit pas.")
    }
  }

  private func read() async {
    do { adopt(try await store.api.voice()) } catch { failure = error as? Failure ?? .offline }
  }

  private func adopt(_ next: VoiceStatus) {
    status = next
    failure = nil
    isAllowed = next.voice.map { VoiceConsent.answer(VoicePermission.kept(store.server), for: $0) == true } ?? false
    key = ""
    service = next.voice?.service
    guard let voice = next.voice else { return }
    language = voice.language ?? ""
    if voice.service == .own { (url, name) = (voice.url, voice.model ?? "") }
  }

  private func save() {
    Task {
      isWorking = true
      defer { isWorking = false }
      let next = await model.attempt {
        guard let service else { return try await store.api.removeVoice() }
        let isOwn = service == .own
        func filled(_ text: String) -> String? { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text.trimmingCharacters(in: .whitespacesAndNewlines) }
        return try await store.api.set(voice: SetVoice(key: filled(key), language: filled(language), model: isOwn ? filled(name) : nil, service: service, url: isOwn ? filled(url) : nil))
      }
      guard let next else { return }
      adopt(next)
      Haptics.drop()
    }
  }
}
