import Foundation
import MerjaKit
import MerjaSSH

/// Des serveurs inventés pour les parcours, qui ne touchent à aucun réseau. Actif seulement avec MERJA_SETUP :
/// « parcours » mène au bout, « manque » réunit les empêchements.
final class FakeSetupWorld: SetupWorld {
  private let lacks: Bool
  init(_ scene: String) { lacks = scene == "manque" }

  var isPhoneOnTailscale: Bool { !lacks }

  private func stream(_ machines: [Machine]) -> AsyncStream<Machine> {
    AsyncStream { found in
      for machine in machines { found.yield(machine) }
      found.finish()
    }
  }

  private func machine(_ address: String, _ name: String?, _ banner: String) -> Machine {
    Machine(address: address, name: name, banner: banner, kind: SSHBanner.kind(banner))
  }

  func nearby() -> AsyncStream<Machine> {
    stream(lacks ? [machine("192.168.1.30", nil, "SSH-2.0-OpenSSH_9.2p1 Debian-2")] : [machine("192.168.1.20", nil, "SSH-2.0-OpenSSH_9.9")])
  }

  func named() -> AsyncStream<Machine> {
    stream(lacks ? [] : [machine("100.101.102.110", "atelier", "SSH-2.0-OpenSSH_9.6p1 Ubuntu-3")])
  }

  func tailscaleMachines(key: String) async throws(TailscaleAccount.Refusal) -> [Machine] { throw .invalidKey }

  func phoneKey() throws -> PhoneKey { PhoneKey(data: Data(repeating: 7, count: 32)) ?? PhoneKey() }

  func probe(host: String, port: Int, user: String) async throws(SSHFailure) -> SSHProbe {
    try? await Task.sleep(for: .milliseconds(300))
    let methods: SSHMethods = !lacks ? [.password, .publicKey] : host == "192.168.1.30" ? .publicKey : .password
    return SSHProbe(
      fingerprint: "SHA256:q1Zr8sVbXn3mT0aYkLw5cHdE2uJpGf7oRiNxQvBzM4A", algorithm: "ssh-ed25519", methods: methods, open: false,
      banner: "SSH-2.0-OpenSSH_9.6p1 Ubuntu-3")
  }

  func open(host: String, port: Int, user: String, secret: SSHSecret, expecting: String) async throws(SSHFailure) -> any SetupLink {
    try? await Task.sleep(for: .milliseconds(300))
    if host == "192.168.1.31" { throw .refused(remaining: .password) }
    if host == "192.168.1.32" { throw .hostKeyChanged(shown: "SHA256:autre") }
    return FakeLink(user: user, hasTailscale: !lacks)
  }

  // Rien n'est écrit sur l'iPhone : la démonstration tient lieu de serveur relié.
  func adopt(_ installation: Installation, name: String, into model: AppModel) async throws {
    try await Task.sleep(for: .milliseconds(500))
    model.added(.demo)
  }

  func claim(_ link: PairingLink, into model: AppModel) async throws { model.added(.demo) }
}

private final class FakeLink: SetupLink {
  private let user: String
  private var hasTailscale: Bool
  init(user: String, hasTailscale: Bool) { (self.user, self.hasTailscale) = (user, hasTailscale) }

  func survey() async throws(SetupFailure) -> ServerFacts {
    var lines = [
      "os=Linux", "arch=x86_64", "host=atelier", "user=\(user)", "uid=\(user == "root" ? 0 : 1000)", "home=/home/\(user)",
      "distro=Ubuntu 24.04.2 LTS", "memory_kb=8000000", "disk_kb=42000000", "systemd=yes", "linger=yes", "tmux=tmux 3.4",
      "git=git version 2.43.0", "curl=yes", "b2sum=yes",
    ]
    if hasTailscale { lines += ["tailscale=yes", "tailscale_ips=100.101.102.110"] }
    guard let facts = ServerFacts((lines + ["end=yes"]).map { "merja:" + $0 }.joined(separator: "\n")) else { throw .noShell("") }
    return facts
  }

  func connect(_ facts: ServerFacts, progress: @escaping @Sendable (SetupStep) -> Void) async throws(SetupFailure) -> SetupOutcome {
    for step: SetupStep in [.notice, .download, .verify, .install, .check, .clean] {
      progress(step)
      // Assez lent pour que le parcours voie la liste avancer.
      do { try await Task.sleep(for: .seconds(1.2)) } catch { throw .cancelled }
    }
    return .installed(
      Installation(
        deviceID: "essai", token: "essai", fingerprint: String(repeating: "a", count: 64), port: 7410, host: "100.101.102.110",
        version: "0.0.0", survives: true))
  }

  func shell(columns: Int, rows: Int) async throws(SSHFailure) -> any SetupShell {
    FakeShell { [weak self] in self?.hasTailscale = true }
  }

  func close() async {}
}

/// Une invite qui répète ce qu'on tape ; Entrée connecte Tailscale et affiche sa page.
private final class FakeShell: SetupShell {
  let output: AsyncStream<Data>
  private let screen: AsyncStream<Data>.Continuation
  private let ran: () -> Void

  init(ran: @escaping () -> Void) {
    (output, screen) = AsyncStream.makeStream(of: Data.self)
    self.ran = ran
    screen.yield(Data("root@atelier:~# ".utf8))
  }

  func send(_ data: Data) async throws(SSHFailure) {
    guard data.contains(13) else {
      screen.yield(data)
      return
    }
    ran()
    screen.yield(Data("\r\nTo authenticate, visit:\r\n\r\n\thttps://login.tailscale.com/a/1a2b3c4d\r\n\r\nSuccess.\r\nroot@atelier:~# ".utf8))
  }

  func resize(columns: Int, rows: Int) async throws(SSHFailure) {}
  func close() { screen.finish() }
}
