import Crypto
import Foundation

/// Signature de `tauri signer sign`, vérifiée comme le fait `release.rs` : elle vaut pour ces octets, cette
/// version et cette architecture, ou pour rien.
public enum Minisign {
  /// Publique par nature : la moitié secrète ne quitte pas la machine qui publie.
  public static let productKey =
    "dW50cnVzdGVkIGNvbW1lbnQ6IG1pbmlzaWduIHB1YmxpYyBrZXk6IENCRTg1QzlDMDg1RTlBRjgKUldUNG1sNEluRnpveTQrOWM0VDE0MmZrRVN2T2V5dDdobXNRU1JRWTJUa0lpSU0vUnBvQkhka0QK"

  public enum Refusal: Error, Equatable, Sendable {
    case unreadable, otherKey, mismatch, otherVersion, otherArchitecture
  }

  /// `digest` : les 64 octets du BLAKE2b-512 du fichier, calculés là où il se trouve (`b2sum`).
  public static func verify(
    digest: Data, signature: String, version: String, arch: String, key: String = productKey
  ) throws(Refusal) {
    guard
      let keyLines = lines(key), keyLines.count >= 2, let public_ = bytes(keyLines[1]), public_.count == 42,
      let signed = lines(signature), signed.count >= 4,
      // « ED » : préhaché. L'ancien format « Ed » signe le fichier entier, que l'iPhone n'a pas.
      let detail = bytes(signed[1]), detail.count == 74, detail.prefix(2).elementsEqual("ED".utf8),
      signed[2].hasPrefix("trusted comment: "), let sealed = bytes(signed[3]), sealed.count == 64,
      let checker = try? Curve25519.Signing.PublicKey(rawRepresentation: public_.suffix(32)),
      digest.count == 64
    else { throw .unreadable }
    guard public_.dropFirst(2).prefix(8).elementsEqual(detail.dropFirst(2).prefix(8)) else { throw .otherKey }
    let comment = signed[2].dropFirst("trusted comment: ".count)
    let signature = Data(detail.suffix(64))
    // La seconde signature couvre le commentaire : le réécrire ne suffit pas.
    guard checker.isValidSignature(signature, for: digest),
      checker.isValidSignature(sealed, for: signature + Data(comment.utf8))
    else { throw .mismatch }
    let parts = comment.split(separator: "\t")
    func said(_ name: String) -> Substring? {
      parts.lazy.compactMap { $0.hasPrefix("\(name):") ? $0.dropFirst(name.count + 1) : nil }.first
    }
    guard said("version").map(String.init) == version else { throw .otherVersion }
    guard said("file").map(String.init) == "merja-agent-\(arch)" else { throw .otherArchitecture }
  }

  private static func bytes(_ text: some StringProtocol) -> Data? { Data(base64Encoded: String(text)) }

  /// Tauri emballe en base64 les fichiers texte de minisign.
  private static func lines(_ wrapped: String) -> [String]? {
    bytes(wrapped.trimmingCharacters(in: .whitespacesAndNewlines))
      .flatMap { String(data: $0, encoding: .utf8) }?
      .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  }
}
