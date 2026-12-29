#if os(Linux)
import Foundation
import MerjaKit
import NIOCore
import NIOPosix
import Testing

@testable import MerjaSSH

/// Contre un vrai sshd, dans le conteneur jetable de `scripts/test-ssh.sh` et nulle part ailleurs :
/// ces essais créent des fichiers système. La variable porte le mot de passe des comptes d'essai.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["MERJA_SSH_LIVE"] != nil))
struct LiveSSHTests {
  let password = ProcessInfo.processInfo.environment["MERJA_SSH_LIVE"] ?? ""
  let host = "127.0.0.1"

  @discardableResult
  private func sh(_ script: String) throws -> String {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", script]
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func fingerprint() throws -> String {
    try sh("ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub | cut -d' ' -f2")
  }

  private func link(_ user: String, _ secret: SSHSecret? = nil) async throws -> SSHLink {
    try await SSHLink.open(host: host, user: user, secret: secret ?? .password(password), expecting: fingerprint())
  }

  private func failure(_ work: () async throws -> some Sendable) async -> SSHFailure? {
    do {
      _ = try await work()
      return nil
    } catch {
      return error as? SSHFailure
    }
  }

  /// Ce que répond l'agent par son adresse Tailscale, certificat comparé à part (`curl -k`).
  private func checkHealth(_ installed: Installation) throws {
    let address = "\(installed.host!):\(installed.port)"
    let shown = try sh("echo | openssl s_client -connect \(address) 2>/dev/null | openssl x509 -noout -fingerprint -sha256")
    #expect(shown.split(separator: "=").last?.replacingOccurrences(of: ":", with: "").lowercased() == installed.fingerprint)
    let health = try sh("curl -sk -w '\\n%{http_code}' -H 'Authorization: Bearer \(installed.token)' https://\(address)/v1/health")
    #expect(health.hasSuffix("\n200") && health.contains("\"version\""), "\(health.suffix(4))")
  }

  private func setUp(_ link: SSHLink, progress: @Sendable (SetupStep) -> Void = { _ in }) async throws -> (ServerFacts, SetupOutcome) {
    let setup = ServerSetup(shell: link, device: "iPhone de l’essai")
    let facts = try await setup.survey()
    return (facts, try await setup.connect(facts, progress: progress))
  }

  private func stopAgents(_ user: String) throws { try sh("pkill -u \(user) -f merja || true") }

  @Test func theProbeSeesTheIdentityAndTheMethodsWithoutASecret() async throws {
    let probe = try await SSHLink.probe(host: host, user: "alice")
    #expect(try probe.fingerprint == fingerprint())
    #expect(probe.algorithm == "ssh-ed25519" && probe.methods == [.password, .publicKey] && !probe.open)
    #expect(probe.banner.hasPrefix("SSH-2.0-OpenSSH") && SSHBanner.kind(probe.banner) == .linux)
    #expect(try await SSHLink.probe(host: host, user: "bob").methods == [.publicKey])
    // Ce que fait Tailscale SSH : « none » suffit.
    #expect(try await SSHLink.probe(host: host, user: "vide").open)
    let open = try await link("vide", SSHSecret.none)
    #expect(try await open.run("id -un").text == "vide\n")
  }

  @Test func refusalsAreDistinct() async throws {
    let wrong = await failure { try await link("alice", .password("faux")) }
    #expect(wrong == .refused(remaining: [.password, .publicKey]))
    let password = await failure { try await link("bob") }
    #expect(password == .refused(remaining: [.publicKey]))
    #expect(await failure { try await SSHLink.probe(host: host, port: 1) }.map { if case .unreachable = $0 { true } else { false } } == true)
    #expect(await failure { try await SSHLink.probe(host: host, port: 2222) } == .incompatible)
    // Un port qui parle autre chose.
    let web = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
      .childChannelInitializer { channel in
        channel.eventLoop.makeCompletedFuture { try channel.pipeline.syncOperations.addHandler(Web()) }
      }
      .bind(host: host, port: 0).get()
    #expect(await failure { try await SSHLink.probe(host: host, port: web.localAddress!.port!) } == .notSSH)
    try await web.close().get()
  }

  @Test func aChangedHostKeyStopsBeforeAnySecret() async throws {
    let other = "SHA256:" + String(repeating: "A", count: 43)
    let refused = await failure {
      try await SSHLink.open(host: host, user: "erin", secret: .password(password), expecting: other)
    }
    #expect(try refused == .hostKeyChanged(shown: fingerprint()))
    try await Task.sleep(for: .milliseconds(500))
    // Le serveur n'a vu aucun essai pour ce compte, même pas « none ».
    #expect(try sh("grep -c 'erin' /tmp/sshd.log || true") == "0")
  }

  @Test func theKeyOfThePhoneOpensAnAccountWithoutPassword() async throws {
    let key = PhoneKey()
    #expect(await failure { try await link("bob", .key(key)) } == .refused(remaining: [.publicKey]))
    try sh("install -d -m 700 -o bob -g bob /home/bob/.ssh; echo \(shellQuote(key.publicLine)) > /home/bob/.ssh/authorized_keys; chown bob /home/bob/.ssh/authorized_keys")
    let opened = try await link("bob", .key(key))
    #expect(try await opened.run("id -un").text == "bob\n")
  }

  @Test func commandsKeepTheirLimits() async throws {
    let link = try await link("alice")
    let result = try await link.run("sh -c 'echo un; echo deux >&2; exit 3'")
    #expect(result.code == 3 && result.text == "un\n" && result.errorText == "deux")
    var big = Data(count: 32 << 20)
    for index in stride(from: 0, to: big.count, by: 4096) { big[index] = UInt8(truncatingIfNeeded: index >> 12) }
    try big.write(to: URL(fileURLWithPath: "/tmp/big"))
    let sent = try await link.run("sha256sum", input: big, limit: .seconds(120))
    #expect(try sent.text.prefix(64) == sh("sha256sum /tmp/big").prefix(64))
    #expect(try await link.run("true", input: big).success)
    #expect(await failure { try await link.run("head -c 5000000 /dev/zero") } == .tooLarge)
    #expect(await failure { try await link.run("sleep 20", limit: .seconds(1)) } == .timeout(notice: nil))
    let task = Task { await failure { try await link.run("sleep 20") } }
    try await Task.sleep(for: .milliseconds(500))
    task.cancel()
    #expect(await task.value == .cancelled)
    #expect(try await link.run("echo encore").text == "encore\n")
    await link.close()
    #expect(await failure { try await link.run("true") } == .interrupted)
  }

  @Test func theShellIsAnInteractiveTerminal() async throws {
    let link = try await link("alice")
    let shell = try await link.shell(columns: 80, rows: 24)
    try await shell.resize(columns: 101, rows: 33)
    try await shell.send(Data("echo \"$TERM\"; stty size; exit 7\n".utf8))
    var text = ""
    for await data in shell.output { text += String(decoding: data, as: UTF8.self) }
    #expect(text.contains("xterm-256color") && text.contains("33 101"), "\(text)")
    #expect(await shell.exitCode() == 7)
  }

  @Test func theAgentIsInstalledThenOnlyPaired() async throws {
    defer { try? stopAgents("alice") }
    let first = try await link("alice")
    let (facts, outcome) = try await setUp(first)
    #expect(!facts.agent && facts.curl && facts.b2sum && !facts.systemd && facts.tailscaleIPs == ["100.101.102.103"])
    guard case .installed(let installed) = outcome else {
      Issue.record("pas installé")
      return
    }
    #expect(installed.host == "100.101.102.103" && installed.survives == true && !installed.deviceID.isEmpty)
    #expect(try sh("ls -A /home/alice/.local/share/merja/incoming 2>/dev/null || true") == "")
    await first.close()
    try checkHealth(installed)

    let again = try await link("alice")
    let (found, second) = try await setUp(again)
    #expect(found.agent)
    guard case .paired(let pairing, _) = second else {
      Issue.record("pas de lien")
      return
    }
    #expect(pairing.host == "100.101.102.103" && pairing.port == installed.port && pairing.fingerprint == installed.fingerprint)
  }

  @Test func withoutCurlTheFileGoesThroughSSH() async throws {
    try sh("mv /usr/bin/curl /usr/bin/curl.off; [ ! -e /usr/bin/wget ] || mv /usr/bin/wget /usr/bin/wget.off")
    defer {
      _ = try? sh("mv /usr/bin/curl.off /usr/bin/curl; [ ! -e /usr/bin/wget.off ] || mv /usr/bin/wget.off /usr/bin/wget")
      try? stopAgents("carol")
    }
    let link = try await link("carol")
    let steps = AsyncStream.makeStream(of: SetupStep.self)
    let (facts, outcome) = try await setUp(link) { steps.continuation.yield($0) }
    steps.continuation.finish()
    #expect(!facts.curl && !facts.wget)
    var seen: [SetupStep] = []
    for await step in steps.stream { seen.append(step) }
    #expect(seen == [.notice, .upload, .verify, .install, .check, .clean])
    guard case .installed(let installed) = outcome else {
      Issue.record("pas installé")
      return
    }
    try sh("mv /usr/bin/curl.off /usr/bin/curl")
    defer { _ = try? sh("mv /usr/bin/curl /usr/bin/curl.off") }
    try checkHealth(installed)
  }

  @Test func aForgedDigestNeverRunsTheAgent() async throws {
    // `b2sum` ment : la signature publiée ne couvre pas ce condensé.
    try sh("printf '#!/bin/sh\\ncat >/dev/null\\nprintf \"%%0128d  -\\\\n\" 0\\n' > /usr/local/bin/b2sum; chmod 755 /usr/local/bin/b2sum")
    defer {
      _ = try? sh("rm /usr/local/bin/b2sum")
      try? stopAgents("dora")
    }
    let link = try await link("dora")
    await #expect(throws: SetupFailure.signatureRefused(.mismatch)) { try await setUp(link) }
    #expect(try sh("ls -d /home/dora/.config/merja /home/dora/.local/share/merja/versions /home/dora/.local/bin/merja-agent /home/dora/.local/share/merja/incoming 2>/dev/null || true") == "")
    #expect(try sh("pgrep -u dora -f merja || true") == "")
  }

  /// Répond comme un serveur web, puis raccroche.
  private final class Web: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    func channelActive(context: ChannelHandlerContext) {
      let channel = context.channel
      channel.writeAndFlush(channel.allocator.buffer(string: "HTTP/1.1 400 Bad Request\r\n\r\n"))
        .whenComplete { _ in channel.close(promise: nil) }
    }
  }
}
#endif
