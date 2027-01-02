import Foundation

/// Un changement de version de l'agent, demandé depuis ce téléphone et suivi jusqu'au bout.
public enum AgentChange: Hashable, Sendable {
  case install(String)
  case goBack(String)

  public var version: String {
    switch self { case .install(let version), .goBack(let version): version }
  }
  public var isInstall: Bool { if case .install = self { true } else { false } }
  public var doing: String {
    switch self {
    case .install(let version): tr("Installation de la version \(version)")
    case .goBack(let version): tr("Retour à la version \(version)")
    }
  }
}

/// Comment il s'est fini.
public enum AgentOutcome: Hashable, Sendable {
  case done(String)
  /// La version choisie n'a pas tenu : celle d'avant est revenue seule.
  case restored(reason: String?)
  case failed(reason: String?)

  init(_ status: UpdateStatus, _ change: AgentChange) {
    self = switch status.phase {
    case .succeeded: .done(change.version)
    case .rolledBack: .restored(reason: status.reason)
    default: .failed(reason: status.reason)
    }
  }
}

extension MerjaAPI {
  /// Demande le changement, puis attend son résultat. L'agent redémarre : son silence de quelques secondes est normal.
  /// Une demande dont la réponse s'est perdue en route est suivie quand même : l'agent, lui, continue.
  public func carry(_ change: AgentChange, pause: Duration = .seconds(1), limit: Duration = .seconds(300)) async throws -> AgentOutcome {
    let before = try await agentUpdate().updatedAtMs
    do {
      switch change {
      case .install: try await installRelease()
      case .goBack: try await rollBackAgent()
      }
    } catch let failure as Failure where failure.isOffline || failure.code == "timeout" {}
    let end = ContinuousClock.now + limit
    while ContinuousClock.now < end {
      try await Task.sleep(for: pause)
      if let status = try? await agentUpdate(), status.phase != .restarting, status.updatedAtMs != before { return AgentOutcome(status, change) }
      try Task.checkCancellation()
    }
    throw Failure("update_unknown")
  }
}
