import Foundation
import Testing

@testable import MerjaKit

/// Les réponses enregistrées sont en français : la démonstration les traduit au chargement.
@Suite struct DemoTongueTests {
  private let demo = DemoServer(folder: Fixtures.folder, pace: .zero)

  @Test func recordedAnswersAreSaidInEnglish() async throws {
    try await Tongue.$forced.withValue(.en) {
      let api = MerjaAPI(demo)
      let sessions = try await api.sessions()
      #expect(sessions.first { $0.id == "demo-4" }?.name == "Invoice totals")
      // Toutes celles que la table touche se décodent encore.
      let chat = try await demo.load("chat-demo-2", Chat.self)
      #expect(String(describing: chat).contains("Which slots should be offered on Saturday?"))
      for name in Fixtures.names where name.hasPrefix("chat-") { _ = try await demo.load(name, Chat.self) }
      let plan = try await demo.load("chat-demo-3", Chat.self)
      #expect(String(describing: plan).contains("# Saturday slots"))
    }
  }

  @Test func frenchAnswersAreLeftAsRecorded() async throws {
    let read = try await demo.recorded("prompts")
    let prompts = try MerjaAPI.decode([SavedPrompt].self, from: read)
    let kept: [SavedPrompt] = try Fixtures.load("prompts")
    // Les dates sont ramenées au présent : le texte, lui, ne bouge pas.
    #expect(prompts.map { [$0.name, $0.text] } == kept.map { [$0.name, $0.text] })
    let english = try await Tongue.$forced.withValue(.en) { try await demo.load("prompts", [SavedPrompt].self) }
    #expect(english.map(\.id) == prompts.map(\.id))
    #expect(english.first?.name == "Explain simply")
  }
}
