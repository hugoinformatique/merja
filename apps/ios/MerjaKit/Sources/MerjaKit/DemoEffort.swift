#if !os(watchOS)
import Foundation

/// La réflexion de l'IA dans la démonstration. Le conseil y tient à quelques mots : le vrai est celui de l'agent.
extension DemoServer {
  /// `nil` : la demande est pour le reste de la démonstration.
  func effortAnswer(_ request: WireRequest, _ path: [String]) throws -> Data? {
    func body<T: Decodable>(_ type: T.Type) throws -> T { try MerjaAPI.decode(type, from: request.body ?? Data()) }
    if request.method == "POST", path == ["launch-options"] { return try answer(options(body(LaunchRequest.self))) }
    guard path.count == 3, path[0] == "sessions", path[2] == "effort" else { return nil }
    guard let index = sessions.firstIndex(where: { $0.id == path[1] }) else { throw Failure("session_not_found") }
    let session = sessions[index]
    let isVibe = session.assistant == "vibe"
    let read = Self.reading(session.kind, session.assistant, model: session.model)
    guard !read.levels.isEmpty else { throw Failure("effort_unavailable") }
    if request.method == "GET" {
      return try answer(SessionEffort(cache: isVibe || session.kind == .codex ? .unknown : .kept, current: session.effort, levels: read.levels, scope: isVibe ? .default : .session))
    }
    let wanted = try body(SetEffort.self)
    guard read.levels.contains(where: { $0.id == wanted.level }) else { throw Failure("invalid_effort") }
    guard !isVibe || wanted.asDefault else { throw Failure("effort_needs_default") }
    guard session.working != true, !session.waiting else { throw Failure("session_busy") }
    sessions[index].effort = wanted.level
    announce(.sessions, session.id)
    return Data()
  }

  private struct Reading {
    var models: [ModelChoice] = []
    var model: String?
    var levels: [EffortLevel] = []
    var saved: String?
  }

  private static func reading(_ kind: SessionKind, _ assistant: String?, model: String?) -> Reading {
    func levels(_ names: String...) -> [EffortLevel] { names.map { EffortLevel(id: $0, step: Effort.step(of: $0)) } }
    switch (kind, assistant) {
    case (.claude, _):
      let models = [
        ModelChoice(id: "opus", name: "Opus 5.6", older: false), ModelChoice(id: "sonnet", name: "Sonnet 5.5", older: false),
        ModelChoice(id: "claude-opus-4-6", name: "Opus 4.6", older: true),
      ]
      return Reading(models: models, model: model ?? "opus", levels: levels("low", "medium", "high", "xhigh", "max"))
    case (.codex, _):
      // Un réglage enregistré : le conseil se montre à côté.
      return Reading(models: [ModelChoice(id: "gpt-6", name: "GPT-6", older: false)], model: model ?? "gpt-6", levels: levels("low", "medium", "high"), saved: "high")
    case (.assistant, "vibe"):
      return Reading(levels: levels("off", "low", "medium", "high", "max"), saved: "medium")
    default:
      return Reading()
    }
  }

  private func options(_ wanted: LaunchRequest) -> LaunchOptions {
    let read = Self.reading(wanted.kind, wanted.assistant, model: wanted.model)
    guard !read.levels.isEmpty else { return LaunchOptions(model: read.model, models: read.models) }
    let text = (wanted.text ?? "").lowercased()
    let advice: EffortAdvice? =
      if text.contains(tr("renomm")) || text.contains(tr("faute")) { EffortAdvice(level: "low", reason: .smallChange) }
      else if text.contains("bug") { EffortAdvice(level: "high", reason: .bug) }
      else { nil }
    let chosen =
      if let saved = read.saved { EffortChoice(from: .saved, level: saved) }
      else if let advice { EffortChoice(from: .advice, level: advice.level) }
      else { EffortChoice(from: .model, level: "medium") }
    let effort = LaunchEffort(advice: advice, chosen: chosen, current: read.saved ?? "medium", levels: read.levels, saved: read.saved)
    return LaunchOptions(effort: effort, model: read.model, models: read.models)
  }
}
#endif
