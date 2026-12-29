import Crypto
import Foundation
import NIOSSH

/// Clé ed25519 propre à cet iPhone. L'app la range dans le Trousseau ; rien n'est écrit ici.
public struct PhoneKey: Sendable {
  let key: Curve25519.Signing.PrivateKey

  public init() { key = Curve25519.Signing.PrivateKey() }

  /// `nil` : ce ne sont pas les 32 octets d'une clé.
  public init?(data: Data) {
    guard let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) else { return nil }
    self.key = key
  }

  /// Secret, à ne ranger que dans le Trousseau.
  public var data: Data { key.rawRepresentation }

  /// Ligne pour `authorized_keys`.
  public var publicLine: String {
    String(openSSHPublicKey: NIOSSHPrivateKey(ed25519Key: key).publicKey) + " merja-iphone"
  }
}
