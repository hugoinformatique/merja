import Crypto
import Foundation
import Testing

@testable import MerjaSSH

struct MinisignTests {
  let digest = ServerSetup.hex(Substring(Published.digest))!

  func check(
    digest: Data? = nil, signature: String = Published.signature, version: String = Published.version,
    arch: String = "x86_64", key: String = Minisign.productKey
  ) -> Minisign.Refusal? {
    do throws(Minisign.Refusal) {
      try Minisign.verify(digest: digest ?? self.digest, signature: signature, version: version, arch: arch, key: key)
      return nil
    } catch {
      return error
    }
  }

  private func unwrapped(_ text: String) -> String { String(decoding: Data(base64Encoded: text)!, as: UTF8.self) }
  private func wrapped(_ text: String) -> String { Data(text.utf8).base64EncodedString() }

  @Test func thePublishedSignatureCoversItsBytesVersionAndArchitecture() {
    #expect(check() == nil)
    var damaged = digest
    damaged[0] ^= 1
    #expect(check(digest: damaged) == .mismatch)
    #expect(check(version: "1.1.2") == .otherVersion)
    #expect(check(arch: "aarch64") == .otherArchitecture)
    #expect(check(signature: "pas du base64 !") == .unreadable)
    #expect(check(digest: Data(digest.prefix(32))) == .unreadable)
    // Le commentaire est signé lui aussi : le réécrire ne suffit pas.
    let renumbered = wrapped(unwrapped(Published.signature).replacingOccurrences(of: "version:1.1.1", with: "version:9.9.9"))
    #expect(check(signature: renumbered, version: "9.9.9") == .mismatch)
  }

  @Test func anotherKeyIsRefused() {
    var blob = Data("Ed".utf8) + Data(repeating: 7, count: 8)
    blob += Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
    let other = wrapped("untrusted comment: x\n\(blob.base64EncodedString())\n")
    #expect(check(key: other) == .otherKey)
    // Même identifiant de clé, autre clé.
    var lines = unwrapped(Minisign.productKey).split(separator: "\n").map(String.init)
    let forged = Data(base64Encoded: lines[1])!.prefix(10) + Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
    lines[1] = forged.base64EncodedString()
    #expect(check(key: wrapped(lines.joined(separator: "\n") + "\n")) == .mismatch)
  }
}
