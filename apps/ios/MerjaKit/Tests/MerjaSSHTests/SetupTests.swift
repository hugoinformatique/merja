import Foundation
import MerjaKit
import Synchronization
import Testing

@testable import MerjaSSH

/// Un serveur en carton : il répond selon ce que la commande contient, et garde tout ce qu'on lui demande.
final class FakeShell: SSHRunning {
  struct Call: Sendable {
    var command: String
    var input: Data
  }
  private let calls = Mutex<[Call]>([])
  private let answer: @Sendable (String) -> SSHOutput
  init(_ answer: @escaping @Sendable (String) -> SSHOutput) { self.answer = answer }
  var made: [Call] { calls.withLock { $0 } }
  func ran(_ part: String) -> Bool { made.contains { $0.command.contains(part) } }

  func run(_ command: String, input: Data, limit: Duration) async throws(SSHFailure) -> SSHOutput {
    calls.withLock { $0.append(Call(command: command, input: input)) }
    return answer(command)
  }
}

private func said(_ text: String, code: Int = 0) -> SSHOutput { SSHOutput(code: code, stdout: Data(text.utf8)) }

private func facts(_ extra: String = "", without: [String] = []) -> ServerFacts {
  let lines = [
    "os=Linux", "arch=x86_64", "home=/home/u", "user=deploy", "uid=1000", "curl=yes", "b2sum=yes", "tailscale=yes",
    "tailscale_ips=100.101.102.103 192.168.1.4",
  ].filter { line in !without.contains { line.hasPrefix($0 + "=") } }
  return ServerFacts((lines + extra.split(separator: " ").map(String.init) + ["end=yes"]).map { "merja:" + $0 }.joined(separator: "\n"))!
}

private let report = """
  {"version":"1.1.1","device_id":"d1","token":"t1","fingerprint":"\(String(repeating: "a", count: 64))","port":7410,\
  "listening":["127.0.0.1:7410","100.101.102.103:7410"],"warnings":[]}
  """

private func server(
  digest: String = Published.digest, fetch: Int = 0, install: SSHOutput = said(report), linger: String = "yes"
) -> FakeShell {
  FakeShell { command in
    if command.contains("b2sum <") { return said("\(digest)  -\n") }
    if command.contains("uninstall") || command.contains("rm -rf") { return said("") }
    if command.contains("install --device") { return install }
    if command.contains("loginctl") { return said(linger + "\n") }
    if command.contains("curl -fsSL") { return said("", code: fetch) }
    return said("")
  }
}

private let loader: ServerSetup.Loader = { url, _ in
  if url == ServerSetup.noticeURL {
    let notice = [
      "version": Published.version,
      "builds": ["x86_64": ["url": "https://example.org/merja-agent-x86_64", "signature": Published.signature]],
    ] as [String: Any]
    return try JSONSerialization.data(withJSONObject: notice)
  }
  return Data("binaire".utf8)
}

struct SetupTests {
  private func connect(_ shell: FakeShell, _ facts: ServerFacts, load: @escaping ServerSetup.Loader = loader) async throws -> SetupOutcome {
    try await ServerSetup(shell: shell, device: "iPhone de l’essai", load: load).connect(facts)
  }

  @Test func aVerifiedAgentIsInstalledOnItsTailscaleAddress() async throws {
    let shell = server()
    guard case .installed(let done) = try await connect(shell, facts("systemd=yes linger=no")) else {
      Issue.record("pas installé")
      return
    }
    #expect(done.host == "100.101.102.103" && done.port == 7410 && done.token == "t1")
    #expect(done.survives == true && done.advice.isEmpty)
    let commands = shell.made.map(\.command)
    let verified = commands.firstIndex { $0.contains("b2sum <") }!
    let sealed = commands.firstIndex { $0.contains("chmod 700") }!
    #expect(verified < sealed && shell.ran("rm -rf") && !shell.ran("uninstall"))
  }

  @Test func withoutLingerTheCommandIsShownAndNeverRun() async throws {
    let shell = server(linger: "no")
    guard case .installed(let done) = try await connect(shell, facts("systemd=yes linger=no", without: ["tailscale", "tailscale_ips"]))
    else {
      Issue.record("pas installé")
      return
    }
    #expect(done.survives == false)
    #expect(done.advice.map(\.kind) == [.linger, .tailscaleMissing])
    #expect(done.advice[0].command == "sudo loginctl enable-linger deploy")
    #expect(!shell.made.contains { $0.command.contains("sudo") })
  }

  @Test func rootIsNotAskedToUseSudo() {
    let root = ServerFacts("merja:os=Linux\nmerja:arch=x86_64\nmerja:home=/root\nmerja:user=root\nmerja:uid=0\nmerja:systemd=yes\nmerja:linger=no\nmerja:end=yes")!
    let commands = ServerSetup.advice(root, linger: false).map(\.command)
    #expect(commands.count == 2 && !commands.contains { $0.contains("sudo") })
  }

  @Test func aWrongSignatureLeavesTheFileNeverExecutable() async {
    var forged = Published.digest
    forged.replaceSubrange(forged.startIndex...forged.startIndex, with: "0")
    let shell = server(digest: forged)
    await #expect(throws: SetupFailure.signatureRefused(.mismatch)) { try await connect(shell, facts()) }
    #expect(!shell.ran("chmod") && !shell.ran("install --device") && !shell.ran("uninstall"))
    #expect(shell.made.last!.command.contains("rm -rf"))
  }

  @Test func withoutCurlOrWgetTheIPhoneSendsTheFile() async throws {
    let shell = server()
    _ = try await connect(shell, facts(without: ["curl"]))
    #expect(!shell.ran("curl -fsSL"))
    #expect(shell.made.first { $0.command.contains("cat >") }?.input == Data("binaire".utf8))
  }

  @Test func aServerThatCannotReachGitHubGetsTheFileToo() async throws {
    let shell = server(fetch: 6)
    _ = try await connect(shell, facts())
    #expect(shell.ran("curl -fsSL") && shell.ran("cat >"))
  }

  @Test func withoutB2sumNothingIsDownloaded() async {
    let shell = server()
    await #expect(throws: SetupFailure.b2sumMissing) { try await connect(shell, facts(without: ["b2sum"])) }
    #expect(shell.made.isEmpty)
  }

  @Test func aFailedFirstInstallIsUndone() async {
    let shell = server(install: said("", code: 1))
    await #expect(throws: SetupFailure.installFailed("")) { try await connect(shell, facts()) }
    #expect(shell.ran("uninstall --force --keep-keys"))
  }

  @Test func anotherVersionIsNeitherReplacedNorRemoved() async {
    let refusal = said(#"{"code":"agent_version_differs","installed":"1.0.0","proposed":"1.1.1"}"#, code: 1)
    let shell = server(install: refusal)
    await #expect(throws: SetupFailure.versionDiffers(installed: "1.0.0", proposed: "1.1.1")) { try await connect(shell, facts()) }
    #expect(!shell.ran("uninstall") && !shell.ran("--replace"))
  }

  @Test func anAgentAlreadyThereOnlyGivesALink() async throws {
    let link = "merja://pair?v=1&host=100.101.102.103&port=7410&fp=\(String(repeating: "b", count: 64))&code=AB12&name=vps"
    let shell = FakeShell { _ in said(link + "\n") }
    let outcome = try await connect(shell, facts("agent=yes"))
    #expect(try outcome == .paired(PairingLink(link), advice: []))
    #expect(shell.made.count == 1 && !shell.ran("install"))
  }

  @Test func anUnsecureAddressIsNotFollowed() async {
    let shell = server()
    let plain: ServerSetup.Loader = { _, _ in
      Data(#"{"version":"1.1.1","builds":{"x86_64":{"url":"http://example.org/a","signature":"x"}}}"#.utf8)
    }
    await #expect(throws: SetupFailure.noticeUnreadable("adresse refusée")) { try await connect(shell, facts(), load: plain) }
    #expect(shell.made.isEmpty)
  }

  @Test func theFactsTolerateNoiseAndMissingTools() {
    let text = "Bienvenue !\nmerja:os=Linux\nmerja:arch=aarch64\nmerja:home=/home/a b\nmerja:uid=1000\nmerja:tmux=\n"
      + "merja:memory_kb=2048000\nmerja:linger=no\nmerja:systemd=yes\nmerja:end=yes\n"
    let facts = ServerFacts(text)!
    #expect(facts.arch == "aarch64" && facts.home == "/home/a b" && facts.tmux == nil)
    #expect(facts.memoryMB == 2000 && facts.diskFreeMB == nil && facts.linger == false)
    #expect(facts.notes == [.gitMissing, .lowMemory, .tailscaleMissing, .lingerOff])
    #expect(ServerFacts("This account is currently not available.") == nil)
  }

  private func sh(_ script: String) throws -> String {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", script]
    process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
  }

  @Test func quotingLeavesNothingToTheShell() throws {
    let text = "a'b \"$HOME\" `id` \\ \n#"
    #expect(try sh("printf %s \(shellQuote(text))") == text)
  }

  // Le relevé vise un serveur Linux : un Mac n'a ni `/proc/meminfo` ni `b2sum`.
  #if os(Linux)
    @Test func theSurveyScriptRunsHere() throws {
      let facts = ServerFacts(try sh(ServerFacts.script))
      #expect(facts?.arch.isEmpty == false && facts?.memoryMB != nil && facts?.b2sum == true)
    }
  #endif

  @Test func thePhoneKeyGoesToTheKeychainAndBack() {
    let key = PhoneKey()
    #expect(key.publicLine.hasPrefix("ssh-ed25519 AAAA") && key.publicLine.hasSuffix(" merja-iphone"))
    #expect(PhoneKey(data: key.data)?.publicLine == key.publicLine)
    #expect(PhoneKey().publicLine != key.publicLine)
    #expect(PhoneKey(data: Data([1, 2])) == nil)
  }
}
