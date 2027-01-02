import Foundation
import MerjaKit

/// Ce qui a servi à se connecter : un refus ne se dit pas pareil pour un mot de passe ou pour une clé.
public enum SSHAttempt: Hashable, Sendable {
  case none, password, key
}

extension Failure {
  public init(ssh failure: SSHFailure, attempt: SSHAttempt = .none) {
    switch failure {
    case .unreachable(let detail): self.init("ssh_unreachable", detail: detail)
    case .timeout(let notice): self.init("ssh_timeout", detail: notice)
    case .notSSH: self.init("ssh_not_ssh")
    case .hostKeyChanged(let shown): self.init("ssh_host_key_changed", detail: shown)
    case .refused(let remaining):
      if remaining.isEmpty {
        self.init("ssh_no_method")
      } else {
        switch attempt {
        case .password: self.init("ssh_password_refused")
        case .key: self.init("ssh_key_refused")
        case .none: self.init("ssh_access_refused")
        }
      }
    case .interrupted: self.init("ssh_interrupted")
    case .incompatible: self.init("ssh_incompatible")
    case .tooLarge: self.init("ssh_too_large")
    case .cancelled: self.init("ssh_cancelled")
    }
  }

  public init(setup failure: SetupFailure, attempt: SSHAttempt = .none) {
    switch failure {
    case .ssh(let ssh): self.init(ssh: ssh, attempt: attempt)
    case .noShell(let detail): self.init("setup_no_shell", detail: Self.said(detail))
    case .unsupportedSystem(let system): self.init("setup_unsupported", detail: Self.said(system))
    case .b2sumMissing: self.init("setup_b2sum")
    case .noticeUnreadable(let detail): self.init("setup_notice", detail: Self.said(detail))
    case .releaseMissing(let arch): self.init("setup_release_missing", detail: arch)
    case .downloadFailed(let detail): self.init("setup_download", detail: Self.said(detail))
    case .signatureRefused(let refusal): self.init("setup_signature", detail: "\(refusal)")
    case .pairFailed(let detail): self.init("setup_pair", detail: Self.said(detail))
    case .versionDiffers(let installed, let proposed):
      self.init("setup_version", detail: tr("installée : \(installed ?? tr("inconnue")), proposée : \(proposed ?? tr("inconnue"))"))
    case .installFailed(let detail): self.init("setup_install", detail: Self.said(detail))
    case .cancelled: self.init("setup_cancelled")
    }
  }

  public init(tailscale refusal: TailscaleAccount.Refusal) {
    switch refusal {
    case .invalidKey: self.init("tailscale_invalid")
    case .refused: self.init("tailscale_refused")
    case .unreachable: self.init("tailscale_unreachable")
    case .unreadable: self.init("tailscale_unreadable")
    }
  }

  private static func said(_ detail: String) -> String? { detail.isEmpty ? nil : detail }
}
