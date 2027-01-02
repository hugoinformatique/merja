import Foundation
import MerjaKit
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

public enum SetupStep: Hashable, Sendable {
  case notice, download, upload, verify, install, check, clean
}

/// Commande à montrer à l'utilisateur. Merja ne lance jamais `sudo`.
public struct SetupAdvice: Hashable, Sendable {
  public enum Kind: Hashable, Sendable { case linger, tailscaleMissing, tailscaleDown }
  public var kind: Kind
  public var command: String

  public init(kind: Kind, command: String) { (self.kind, self.command) = (kind, command) }
}

public struct Installation: Equatable, Sendable {
  public var deviceID: String
  /// Secret : à ranger dans le Trousseau.
  public var token: String
  public var fingerprint: String
  public var port: Int
  /// `nil` : l'agent n'écoute sur aucune adresse Tailscale, l'iPhone ne peut pas encore le joindre.
  public var host: String?
  public var version: String
  public var warnings: [String]
  /// `false` : systemd arrêtera l'agent à la fermeture de la session SSH. `nil` : inconnu.
  public var survives: Bool?
  public var advice: [SetupAdvice]

  public init(
    deviceID: String, token: String, fingerprint: String, port: Int, host: String?, version: String, warnings: [String] = [],
    survives: Bool?, advice: [SetupAdvice] = []
  ) {
    (self.deviceID, self.token, self.fingerprint, self.port, self.host) = (deviceID, token, fingerprint, port, host)
    (self.version, self.warnings, self.survives, self.advice) = (version, warnings, survives, advice)
  }
}

public enum SetupOutcome: Equatable, Sendable {
  case installed(Installation)
  /// Un agent était déjà là. Sa version n'a pas été touchée.
  case paired(PairingLink, advice: [SetupAdvice])
}

public enum SetupFailure: Error, Equatable, Sendable {
  case ssh(SSHFailure)
  case noShell(String)
  case unsupportedSystem(String)
  case b2sumMissing
  case noticeUnreadable(String)
  case releaseMissing(String)
  case downloadFailed(String)
  case signatureRefused(Minisign.Refusal)
  case pairFailed(String)
  case versionDiffers(installed: String?, proposed: String?)
  case installFailed(String)
  case cancelled
}

public struct ServerSetup: Sendable {
  /// Lit une adresse `https` depuis l'iPhone, avec une taille au plus.
  public typealias Loader = @Sendable (URL, Int) async throws -> Data

  public static let noticeURL = URL(string: "https://github.com/hugoinformatique/merja/releases/latest/download/agent.json")!
  private static let noticeLimit = 64 << 10
  private static let binaryLimit = 64 << 20
  private static let incoming = "\"$HOME/.local/share/merja/incoming\""
  private static let binary = "\"$HOME/.local/share/merja/incoming/merja-agent\""

  private let shell: any SSHRunning
  private let device: String
  private let load: Loader

  public init(shell: any SSHRunning, device: String, load: @escaping Loader = ServerSetup.download) {
    (self.shell, self.device, self.load) = (shell, device, load)
  }

  public static let download: Loader = { url, limit in
    let (data, response) = try await URLSession.shared.data(from: url)
    guard response.url?.scheme == "https", (response as? HTTPURLResponse)?.statusCode == 200, data.count <= limit else {
      throw URLError(.badServerResponse)
    }
    return data
  }

  public func survey() async throws(SetupFailure) -> ServerFacts {
    let output = try await run(ServerFacts.script, limit: .seconds(20))
    guard let facts = ServerFacts(output.text) else { throw .noShell(output.errorText) }
    return facts
  }

  /// Relie le serveur : lien si un agent est là, installation sinon.
  public func connect(
    _ facts: ServerFacts, progress: @Sendable (SetupStep) -> Void = { _ in }
  ) async throws(SetupFailure) -> SetupOutcome {
    if facts.agent {
      progress(.check)
      let link = try await pair()
      return .paired(link, advice: Self.advice(facts, linger: facts.linger))
    }
    return .installed(try await install(facts, progress))
  }

  private func pair() async throws(SetupFailure) -> PairingLink {
    // Un agent jamais mis à jour depuis le changement de nom n'a que l'ancien : ses dossiers le désignent.
    let script = """
      [ -x "$HOME/.local/bin/merja-agent" ] && exec "$HOME/.local/bin/merja-agent" pair
      for agent in "$HOME"/.local/bin/*-agent; do
        name=${agent##*/}; name=${name%-agent}
        [ -x "$agent" ] && [ -d "$HOME/.local/share/$name/versions" ] && [ -f "$HOME/.config/$name/devices.json" ] &&
          exec "$agent" pair
      done
      echo "no agent here" >&2; exit 127
      """
    let output = try await run(script)
    let line = output.text.split(whereSeparator: \.isNewline).last { $0.hasPrefix("merja://") }
    guard output.success, let line, let link = try? PairingLink(String(line)) else {
      throw .pairFailed(output.errorText)
    }
    return link
  }

  private struct Notice: Decodable {
    struct Build: Decodable {
      var url: String
      var signature: String
    }
    var version: String
    var builds: [String: Build]
  }

  private struct Report: Decodable {
    var device_id: String
    var token: String
    var fingerprint: String
    var port: Int
    var listening: [String]
    var warnings: [String]
  }

  private struct Refusal: Decodable {
    var code: String
    var installed: String?
    var proposed: String?
  }

  private static func secure(_ text: String) -> URL? {
    guard !text.contains(where: { $0.isWhitespace || $0.asciiValue.map { $0 < 32 } == true }),
      let url = URL(string: text), url.scheme == "https", url.host() != nil
    else { return nil }
    return url
  }

  private func install(_ facts: ServerFacts, _ progress: @Sendable (SetupStep) -> Void) async throws(SetupFailure) -> Installation {
    let arch: String
    switch facts.arch {
    case "x86_64", "amd64": arch = "x86_64"
    case "aarch64", "arm64": arch = "aarch64"
    default: throw .unsupportedSystem(facts.arch)
    }
    guard facts.b2sum else { throw .b2sumMissing }

    progress(.notice)
    let notice: Notice
    do {
      notice = try JSONDecoder().decode(Notice.self, from: await load(Self.noticeURL, Self.noticeLimit))
    } catch {
      throw Task.isCancelled ? .cancelled : .noticeUnreadable("\(error)")
    }
    guard let build = notice.builds[arch] else { throw .releaseMissing(arch) }
    guard let url = Self.secure(build.url) else { throw .noticeUnreadable(tr("adresse refusée")) }

    // Vrai une fois la signature acceptée : avant, le fichier n'est jamais exécuté.
    var trusted = false
    do {
      try await fetch(url, facts, progress)
      progress(.verify)
      let digest = try await checked(run("b2sum < \(Self.binary)")) { .downloadFailed($0) }
      guard let digest = Self.hex(digest.prefix { !$0.isWhitespace }) else { throw SetupFailure.downloadFailed("b2sum") }
      do {
        try Minisign.verify(digest: digest, signature: build.signature, version: notice.version, arch: arch)
      } catch {
        throw SetupFailure.signatureRefused(error)
      }
      _ = try await checked(run("chmod 700 \(Self.binary)")) { .installFailed($0) }
      trusted = true

      progress(.install)
      let output = try await run("\(Self.binary) install --device \(shellQuote(device))", limit: .seconds(60))
      if !output.success, let said = try? JSONDecoder().decode(Refusal.self, from: output.stdout),
        said.code == "agent_version_differs"
      {
        // Un agent est là finalement : surtout ne rien défaire.
        trusted = false
        throw SetupFailure.versionDiffers(installed: said.installed, proposed: said.proposed)
      }
      guard output.success, let report = try? JSONDecoder().decode(Report.self, from: output.stdout) else {
        throw SetupFailure.installFailed(output.errorText)
      }

      progress(.check)
      let linger = await lingering(facts)
      progress(.clean)
      await clean(undo: false)
      let address = report.listening.lazy.compactMap { entry -> (String, Int)? in
        let parts = entry.split(separator: ":")
        guard parts.count == 2, Doorstep.isTailscale(String(parts[0])), let port = Int(parts[1]) else { return nil }
        return (String(parts[0]), port)
      }.first
      return Installation(
        deviceID: report.device_id, token: report.token, fingerprint: report.fingerprint,
        port: address?.1 ?? report.port, host: address?.0, version: notice.version, warnings: report.warnings,
        survives: facts.systemd ? linger : true, advice: Self.advice(facts, linger: linger))
    } catch {
      await clean(undo: trusted)
      throw error as? SetupFailure ?? .installFailed("\(error)")
    }
  }

  /// Le serveur télécharge lui-même ; s'il ne le peut pas, l'iPhone le fait et envoie le fichier.
  private func fetch(_ url: URL, _ facts: ServerFacts, _ progress: @Sendable (SetupStep) -> Void) async throws(SetupFailure) {
    let fresh = "set -e; umask 077; mkdir -p \(Self.incoming); rm -f \(Self.binary)\n"
    if facts.curl || facts.wget {
      progress(.download)
      let address = shellQuote(url.absoluteString)
      let command = facts.curl
        ? "curl -fsSL --proto '=https' --proto-redir '=https' --max-redirs 5 --connect-timeout 15 --max-time 600 --max-filesize \(Self.binaryLimit) -o \(Self.binary) -- \(address)"
        : "wget --https-only -q -T 30 -O \(Self.binary) -- \(address)"
      if try await run(fresh + command, limit: .seconds(630)).success { return }
    }
    progress(.upload)
    let content: Data
    do {
      content = try await load(url, Self.binaryLimit)
    } catch {
      throw Task.isCancelled ? .cancelled : .downloadFailed("\(error)")
    }
    _ = try await checked(run(fresh + "cat > \(Self.binary)", input: content, limit: .seconds(900))) { .downloadFailed($0) }
  }

  private func lingering(_ facts: ServerFacts) async -> Bool? {
    guard facts.systemd else { return facts.linger }
    let output = try? await run("loginctl show-user \"$(id -u)\" --property=Linger --value")
    switch output?.text.trimmingCharacters(in: .whitespacesAndNewlines) {
    case "yes": return true
    case "no": return false
    default: return nil
    }
  }

  /// Hors de la tâche en cours : une annulation ne doit pas laisser une installation à moitié faite.
  private func clean(undo: Bool) async {
    let undoing = undo ? "\(Self.binary) uninstall --force --keep-keys\n" : ""
    await Task {
      _ = try? await run(undoing + "rm -rf \(Self.incoming)")
    }.value
  }

  public static func advice(_ facts: ServerFacts, linger: Bool?) -> [SetupAdvice] {
    var advice: [SetupAdvice] = []
    // Une Debian minimale ouverte en root n'a pas toujours `sudo`, et n'en a pas besoin.
    let sudo = facts.root ? "" : "sudo "
    if facts.systemd && linger == false {
      let user = facts.user.allSatisfy { $0.isLetter || $0.isNumber || "-_.".contains($0) } ? facts.user : shellQuote(facts.user)
      advice.append(SetupAdvice(kind: .linger, command: "\(sudo)loginctl enable-linger \(user)"))
    }
    if !facts.tailscale {
      advice.append(SetupAdvice(kind: .tailscaleMissing, command: "curl -fsSL https://tailscale.com/install.sh | sh && \(sudo)tailscale up"))
    } else if facts.tailscaleIPs.isEmpty {
      advice.append(SetupAdvice(kind: .tailscaleDown, command: "\(sudo)tailscale up"))
    }
    return advice
  }

  static func hex(_ text: Substring) -> Data? {
    guard text.count == 128, text.allSatisfy(\.isHexDigit) else { return nil }
    var data = Data()
    var index = text.startIndex
    while index < text.endIndex {
      let next = text.index(index, offsetBy: 2)
      guard let byte = UInt8(text[index..<next], radix: 16) else { return nil }
      data.append(byte)
      index = next
    }
    return data
  }

  /// Exécute un script avec `sh`, quel que soit le shell de l'utilisateur.
  private func run(_ script: String, input: Data = Data(), limit: Duration = .seconds(60)) async throws(SetupFailure) -> SSHOutput {
    do {
      return try await shell.run("sh -c \(shellQuote(script))", input: input, limit: limit)
    } catch {
      throw error == .cancelled ? .cancelled : .ssh(error)
    }
  }

  private func checked(_ output: SSHOutput, _ failure: (String) -> SetupFailure) throws(SetupFailure) -> String {
    guard output.success else { throw failure(output.errorText) }
    return output.text
  }
}
