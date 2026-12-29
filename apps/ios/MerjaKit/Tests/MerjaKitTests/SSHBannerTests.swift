import Testing

@testable import MerjaKit

struct SSHBannerTests {
  @Test func theSystemIsOnlyNamedWhenTheBannerSaysIt() {
    let cases: [(String, Machine.Kind)] = [
      ("SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13.5", .linux),
      ("SSH-2.0-OpenSSH_9.2p1 Debian-2+deb12u3", .linux),
      ("SSH-2.0-OpenSSH_8.4p1 Raspbian-5+deb11u3", .linux),
      ("SSH-2.0-Tailscale", .linux),
      ("SSH-2.0-OpenSSH_9.6 FreeBSD-20240104", .freebsd),
      ("SSH-2.0-OpenSSH_for_Windows_9.5", .windows),
      ("SSH-2.0-dropbear_2022.83", .network),
      ("SSH-2.0-Cisco-1.25", .network),
      ("SSH-2.0-ROSSSH", .network),
      // macOS, Fedora, Arch : la même bannière.
      ("SSH-2.0-OpenSSH_9.9", .unknown),
      ("HTTP/1.1 400 debian", .unknown),
    ]
    for (banner, kind) in cases { #expect(SSHBanner.kind(banner) == kind, "\(banner)") }
  }
}
