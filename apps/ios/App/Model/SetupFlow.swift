import Foundation
import MerjaKit
import MerjaSSH
import Observation
import UIKit

enum SetupPage: Hashable {
  case tailscaleKey, access, check, install, done, tools
  /// La commande à écrire d'avance.
  case terminal(String)
}

enum InstallState: Equatable {
  case idle, running, done
  /// Sans ce réglage, l'agent s'arrête à la fermeture de la connexion.
  case needsLinger(SetupAdvice)
  case failed(Failure)
}

/// La configuration d'un serveur, du choix de la machine à la liaison. Aucun secret n'y est gardé.
@Observable final class SetupFlow {
  var path: [SetupPage] = []

  private(set) var list = MachineList()
  private(set) var isSearching = true
  private(set) var isPhoneConnected = true

  private(set) var place: ServerPlace?
  private(set) var name = ""
  var user = ""
  private(set) var probe: SSHProbe?
  private(set) var key: PhoneKey?
  private(set) var accessFailure: Failure?
  private(set) var isProbing = false
  private(set) var isOpening = false
  /// L'empreinte vue en premier : la connexion n'en acceptera pas d'autre.
  private(set) var fingerprint: String?

  private(set) var facts: ServerFacts?
  private(set) var checkFailure: Failure?

  private(set) var install = InstallState.idle
  private(set) var steps: [SetupStep] = []
  private(set) var isLinking = false
  /// Une vérification n'a pas trouvé le réglage attendu.
  private(set) var isStillStopping = false

  @ObservationIgnored let world: any SetupWorld
  private(set) var link: (any SetupLink)?
  @ObservationIgnored private var probedUser = ""
  /// Ce que le serveur a rendu, tant que l'iPhone n'est pas relié.
  @ObservationIgnored private var outcome: SetupOutcome?
  @ObservationIgnored private var ignoresLinger = false
  @ObservationIgnored private var work: Task<Void, Never>?
  @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid

  init(world: any SetupWorld) { self.world = world }

  // MARK: Les machines

  /// Jusqu'à la fin de l'écran : Tailscale peut se connecter entre-temps.
  func watchPhone() async {
    while !Task.isCancelled {
      let connected = world.isPhoneOnTailscale
      let appeared = connected && !isPhoneConnected
      isPhoneConnected = connected
      if appeared { Task { await search() } }
      try? await Task.sleep(for: .seconds(2))
    }
  }

  func search() async {
    isSearching = true
    let (local, tailnet) = (world.nearby(), world.named())
    async let wifi: Void = gather(local)
    async let names: Void = gather(tailnet)
    _ = await (wifi, names)
    if !Task.isCancelled { isSearching = false }
  }

  private func gather(_ found: AsyncStream<Machine>) async {
    for await machine in found { list.add(machine) }
  }

  /// La clé sert à cet appel et n'est gardée nulle part.
  func addTailscaleMachines(key: String) async -> Result<Int, Failure> {
    do throws(TailscaleAccount.Refusal) {
      let found = try await world.tailscaleMachines(key: key)
      for machine in found { list.add(machine) }
      return .success(found.count)
    } catch {
      return .failure(Failure(tailscale: error))
    }
  }

  // MARK: L'accès

  func choose(_ chosen: ServerPlace, name: String?) {
    close()
    (place, self.name, user) = (chosen, name ?? chosen.host, chosen.user ?? "")
    (probe, accessFailure, fingerprint, facts, checkFailure, isProbing, isOpening) = (nil, nil, nil, nil, nil, false, false)
    install = .idle
    path.append(.access)
  }

  private var account: String { user.isEmpty ? "root" : user }

  func look() async {
    guard let place, !isProbing else { return }
    (isProbing, accessFailure) = (true, nil)
    defer { isProbing = false }
    do throws(SSHFailure) { try await relook(place) } catch { accessFailure = Failure(ssh: error) }
  }

  /// Relève ce que le serveur accepte pour cet utilisateur, sans rien lui envoyer.
  private func relook(_ place: ServerPlace) async throws(SSHFailure) {
    let asked = account
    let found = try await world.probe(host: place.host, port: place.port, user: asked)
    guard self.place == place else { throw .cancelled }
    if let fingerprint, fingerprint != found.fingerprint { throw .hostKeyChanged(shown: found.fingerprint) }
    (probe, probedUser, fingerprint) = (found, asked, found.fingerprint)
    if found.methods.contains(.publicKey), !found.open, key == nil {
      do { key = try world.phoneKey() } catch { accessFailure = error as? Failure }
    }
  }

  func open(password: String, usesKey: Bool) async {
    guard let place, !isOpening else { return }
    (isOpening, accessFailure) = (true, nil)
    defer { isOpening = false }
    var attempt = SSHAttempt.none
    do throws(SSHFailure) {
      // Tailscale SSH peut laisser entrer un utilisateur et pas un autre.
      if probedUser != account { try await relook(place) }
      guard let probe, let fingerprint else { return }
      var secret = SSHSecret.none
      if !probe.open {
        if usesKey, let key {
          (secret, attempt) = (.key(key), .key)
        } else {
          guard !password.isEmpty else { return }
          (secret, attempt) = (.password(password), .password)
        }
      }
      let opened = try await world.open(host: place.host, port: place.port, user: account, secret: secret, expecting: fingerprint)
      guard self.place == place, !Task.isCancelled else { return await opened.close() }
      await link?.close()
      (link, facts, checkFailure) = (opened, nil, nil)
      Haptics.drop()
      path.append(.check)
    } catch {
      Haptics.failure()
      accessFailure = Failure(ssh: error, attempt: attempt)
    }
  }

  // MARK: La vérification

  func survey() async {
    guard let link else { return }
    checkFailure = nil
    do throws(SetupFailure) { facts = try await link.survey() } catch {
      if error != .cancelled { checkFailure = Failure(setup: error) }
    }
  }

  /// Revient à l'écran d'accès, la connexion perdue.
  func reconnect() {
    close()
    path = [.access]
  }

  // MARK: L'installation

  var isInstalling: Bool { install == .running }

  func start(into model: AppModel) {
    (outcome, ignoresLinger, steps, install) = (nil, false, [], .idle)
    path.append(.install)
    run(into: model)
  }

  func retry(into model: AppModel) {
    // Un agent installé garde son jeton ici : seule la liaison repart. Sinon tout se relit.
    if case .installed(let made)? = outcome, made.host != nil {} else { (outcome, steps) = (nil, []) }
    run(into: model)
  }

  func cancel() { work?.cancel() }

  /// Après la commande tapée dans le terminal.
  func checkLinger(into model: AppModel) async {
    guard case .needsLinger = install else { return }
    await survey()
    if let checkFailure {
      install = .failed(checkFailure)
      return
    }
    guard case .needsLinger = install, let facts else { return }
    if facts.linger == false { isStillStopping = true } else { proceed(into: model) }
  }

  func proceed(into model: AppModel) {
    ignoresLinger = true
    run(into: model)
  }

  private func run(into model: AppModel) {
    guard work == nil else { return }
    (install, isStillStopping) = (.running, false)
    stayAwake()
    work = Task {
      await perform(into: model)
      (work, isLinking) = (nil, false)
      rest()
    }
  }

  private func perform(into model: AppModel) async {
    do {
      if outcome == nil { try await connect() }
      switch outcome {
      case .installed(let made)?:
        if made.survives == false, !ignoresLinger, let advice = made.advice.first(where: { $0.kind == .linger }) {
          install = .needsLinger(advice)
          return
        }
        isLinking = true
        try await world.adopt(made, name: facts?.host.isEmpty == false ? facts?.host ?? name : name, into: model)
      case .paired(let pairing, let advice)?:
        if !ignoresLinger, let advice = advice.first(where: { $0.kind == .linger }) {
          install = .needsLinger(advice)
          return
        }
        isLinking = true
        try await world.claim(pairing, into: model)
      case nil:
        return
      }
      outcome = nil
      install = .done
      close()
      path = [.done]
    } catch {
      // Un code de liaison ne sert qu'une fois : le prochain essai en demande un autre.
      if case .paired? = outcome { outcome = nil }
      Haptics.failure()
      install = .failed(
        (error as? SetupFailure).map { Failure(setup: $0) } ?? error as? Failure
          ?? (error is CancellationError ? Failure("setup_cancelled") : Failure("setup_install", detail: error.localizedDescription)))
    }
  }

  private func connect() async throws {
    guard let link else { throw SetupFailure.ssh(.interrupted) }
    steps = []
    let found = try await link.survey()
    facts = found
    // L'avancement arrive hors du fil principal : un flux le ramène dans l'ordre.
    let (progress, sink) = AsyncStream.makeStream(of: SetupStep.self)
    let shown = Task { for await step in progress { steps.append(step) } }
    defer { sink.finish() }
    outcome = try await link.connect(found) { sink.yield($0) }
    sink.finish()
    await shown.value
  }

  private func stayAwake() {
    UIApplication.shared.isIdleTimerDisabled = true
    background = UIApplication.shared.beginBackgroundTask(withName: "merja.installation") { [weak self] in
      // iOS appelle sur le fil principal quand le temps accordé s'épuise.
      guard let flow = self else { return }
      MainActor.assumeIsolated { flow.endBackground() }
    }
  }

  private func rest() {
    UIApplication.shared.isIdleTimerDisabled = false
    endBackground()
  }

  private func endBackground() {
    guard background != .invalid else { return }
    UIApplication.shared.endBackgroundTask(background)
    background = .invalid
  }

  func close() {
    work?.cancel()
    let open = link
    link = nil
    if let open { Task { await open.close() } }
  }
}
