import Foundation
@testable import MerjaKit
import Testing

@testable import MerjaSSH

struct SetupWordsTests {
  private static let ssh: [SSHFailure] = [
    .unreachable("x"), .timeout(notice: nil), .notSSH, .hostKeyChanged(shown: "SHA256:x"), .refused(remaining: .password),
    .refused(remaining: []), .interrupted, .incompatible, .tooLarge, .cancelled,
  ]

  private func expectWords(_ failure: Failure) {
    #expect(Failure.words[failure.code] != nil, "\(failure.code)")
  }

  @Test func everyFailureHasItsWords() {
    for failure in Self.ssh {
      for attempt in [SSHAttempt.none, .password, .key] { expectWords(Failure(ssh: failure, attempt: attempt)) }
    }
    let setup: [SetupFailure] = [
      .noShell(""), .unsupportedSystem("mips"), .b2sumMissing, .noticeUnreadable("x"), .releaseMissing("x86_64"), .downloadFailed(""),
      .signatureRefused(.mismatch), .pairFailed(""), .versionDiffers(installed: nil, proposed: "1.0.0"), .installFailed("x"), .cancelled,
    ]
    for failure in setup + Self.ssh.map(SetupFailure.ssh) { expectWords(Failure(setup: failure)) }
    for refusal in [TailscaleAccount.Refusal.invalidKey, .refused, .unreachable, .unreadable] { expectWords(Failure(tailscale: refusal)) }
    for code in ["setup_no_address", "setup_unreachable"] { expectWords(Failure(code)) }
  }

  @Test func tellsWhatWasRefused() {
    #expect(Failure(ssh: .refused(remaining: .password), attempt: .password).code == "ssh_password_refused")
    #expect(Failure(ssh: .refused(remaining: .publicKey), attempt: .key).code == "ssh_key_refused")
    #expect(Failure(ssh: .refused(remaining: []), attempt: .password).code == "ssh_no_method")
    #expect(Failure(setup: .ssh(.hostKeyChanged(shown: "SHA256:autre"))).detail == "SHA256:autre")
    #expect(Failure(setup: .versionDiffers(installed: nil, proposed: "1.0.0")).detail == "installée : inconnue, proposée : 1.0.0")
  }
}
