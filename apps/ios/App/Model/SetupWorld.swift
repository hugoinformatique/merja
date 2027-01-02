import Foundation
import MerjaKit
import MerjaSSH
import Security
import UIKit

/// Tout ce que la configuration d'un serveur demande au monde extérieur. Les parcours s'en font un faux.
protocol SetupWorld: AnyObject {
  var isPhoneOnTailscale: Bool { get }
  func nearby() -> AsyncStream<Machine>
  func named() -> AsyncStream<Machine>
  func tailscaleMachines(key: String) async throws(TailscaleAccount.Refusal) -> [Machine]
  func phoneKey() throws -> PhoneKey
  func probe(host: String, port: Int, user: String) async throws(SSHFailure) -> SSHProbe
  func open(host: String, port: Int, user: String, secret: SSHSecret, expecting: String) async throws(SSHFailure) -> any SetupLink
  /// Relie l'agent tout juste installé, une fois sûr qu'il répond à cet iPhone.
  func adopt(_ installation: Installation, name: String, into model: AppModel) async throws
  func claim(_ link: PairingLink, into model: AppModel) async throws
}

/// La connexion SSH ouverte.
protocol SetupLink: AnyObject {
  func survey() async throws(SetupFailure) -> ServerFacts
  func connect(_ facts: ServerFacts, progress: @escaping @Sendable (SetupStep) -> Void) async throws(SetupFailure) -> SetupOutcome
  func shell(columns: Int, rows: Int) async throws(SSHFailure) -> any SetupShell
  func close() async
}

protocol SetupShell: AnyObject {
  var output: AsyncStream<Data> { get }
  func send(_ data: Data) async throws(SSHFailure)
  func resize(columns: Int, rows: Int) async throws(SSHFailure)
  func close()
}

enum SetupWorlds {
  static var current: any SetupWorld {
    if let scene = ProcessInfo.processInfo.environment["MERJA_SETUP"] { FakeSetupWorld(scene) } else { RealSetupWorld() }
  }
}

final class RealSetupWorld: SetupWorld {
  var isPhoneOnTailscale: Bool { TailscaleAddress.current != nil }

  func nearby() -> AsyncStream<Machine> {
    // Les essais ne sondent pas le réseau de la machine qui les fait tourner.
    guard ProcessInfo.processInfo.environment["MERJA_TRY"] == nil, let wifi = LocalScan.wifi() else { return AsyncStream { $0.finish() } }
    return LocalScan.machines(address: wifi.address, mask: wifi.mask)
  }

  func named() -> AsyncStream<Machine> { TailnetNames.machines() }

  func tailscaleMachines(key: String) async throws(TailscaleAccount.Refusal) -> [Machine] {
    try await TailscaleAccount().machines(key: key)
  }

  /// Créée à la première demande et gardée : elle est peut-être déjà collée chez l'hébergeur.
  func phoneKey() throws -> PhoneKey {
    let item: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: "merja.phonekey", kSecAttrAccount: "ssh",
      kSecUseDataProtectionKeychain: true,
    ]
    var search = item
    search[kSecReturnData] = true
    var found: CFTypeRef?
    let status = SecItemCopyMatching(search as CFDictionary, &found)
    if status == errSecSuccess, let data = found as? Data, let key = PhoneKey(data: data) { return key }
    // Illisible pour une autre raison que son absence : surtout ne pas la remplacer.
    guard status == errSecItemNotFound else { throw Failure("vault_failed", detail: tr("Trousseau : \(status)")) }
    let key = PhoneKey()
    var new = item
    new[kSecValueData] = key.data
    new[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let added = SecItemAdd(new as CFDictionary, nil)
    guard added == errSecSuccess else { throw Failure("vault_failed", detail: tr("Trousseau : \(added)")) }
    return key
  }

  func probe(host: String, port: Int, user: String) async throws(SSHFailure) -> SSHProbe {
    try await SSHLink.probe(host: host, port: port, user: user)
  }

  func open(host: String, port: Int, user: String, secret: SSHSecret, expecting: String) async throws(SSHFailure) -> any SetupLink {
    RealLink(try await SSHLink.open(host: host, port: port, user: user, secret: secret, expecting: expecting))
  }

  func adopt(_ installation: Installation, name: String, into model: AppModel) async throws {
    guard let host = installation.host else { throw Failure("setup_no_address") }
    let api = MerjaAPI(PinnedWire(host: host, port: installation.port, fingerprint: installation.fingerprint, token: installation.token))
    // L'agent vient de démarrer : quelques essais avant de conclure.
    var attempt = 1
    while true {
      do {
        _ = try await api.health()
        break
      } catch let failure as Failure where failure.isFinal {
        throw failure
      } catch {
        if Task.isCancelled { throw CancellationError() }
        if attempt == 3 { throw Failure("setup_unreachable", detail: (error as? Failure)?.detail ?? "\(host):\(installation.port)") }
        attempt += 1
        try await Task.sleep(for: .seconds(2))
      }
    }
    try model.adopt(
      Server(id: installation.deviceID, name: name, host: host, port: installation.port, fingerprint: installation.fingerprint),
      token: installation.token)
  }

  func claim(_ link: PairingLink, into model: AppModel) async throws { try await model.claim(link) }
}

private final class RealLink: SetupLink {
  private let link: SSHLink
  init(_ link: SSHLink) { self.link = link }

  private var setup: ServerSetup { ServerSetup(shell: link, device: UIDevice.current.name) }

  func survey() async throws(SetupFailure) -> ServerFacts { try await setup.survey() }

  func connect(_ facts: ServerFacts, progress: @escaping @Sendable (SetupStep) -> Void) async throws(SetupFailure) -> SetupOutcome {
    try await setup.connect(facts, progress: progress)
  }

  func shell(columns: Int, rows: Int) async throws(SSHFailure) -> any SetupShell {
    RealShell(try await link.shell(columns: columns, rows: rows))
  }

  func close() async { await link.close() }
}

private final class RealShell: SetupShell {
  private let shell: SSHShell
  init(_ shell: SSHShell) { self.shell = shell }
  var output: AsyncStream<Data> { shell.output }
  func send(_ data: Data) async throws(SSHFailure) { try await shell.send(data) }
  func resize(columns: Int, rows: Int) async throws(SSHFailure) { try await shell.resize(columns: columns, rows: rows) }
  func close() { shell.close() }
}
