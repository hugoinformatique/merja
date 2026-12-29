import Foundation
import Testing

@testable import MerjaKit

struct ServerPlaceTests {
  @Test func readsTheUsualForms() {
    #expect(ServerPlace("192.168.1.4")?.host == "192.168.1.4")
    #expect(ServerPlace("  vps.exemple.fr ")?.port == 22)
    let full = ServerPlace("deploy@mon-serveur:2222")
    #expect(full?.user == "deploy" && full?.host == "mon-serveur" && full?.port == 2222)
    #expect(ServerPlace("atelier")?.user == nil)
  }

  @Test(arguments: [
    "", "a b", "hote;reboot", "$(id)", "a|b", "-oProxy=x", "root@-x", "-u@hote", "@hote", "hote:", "hote:0", "hote:65536", "hote:+22",
    "hote:22:23", "a@b@c", "999.1.1.1", "192.168.1", "fd7a::1", "hote/chemin", "a..b", "é.fr",
  ])
  func refusesTheRest(_ text: String) {
    #expect(ServerPlace(text) == nil)
  }

  @Test func keepsOneRowByAddressAndLinuxFirst() {
    var list = MachineList()
    list.add(Machine(address: "192.168.1.9", kind: .unknown))
    list.add(Machine(address: "100.64.0.2", name: "zeta", kind: .linux))
    list.add(Machine(address: "192.168.1.3", kind: .windows))
    list.add(Machine(address: "192.168.1.5", kind: .network))
    list.add(Machine(address: "192.168.1.6", kind: .freebsd))
    list.add(Machine(address: "100.64.0.2", banner: "SSH-2.0-OpenSSH_9.6 Ubuntu", kind: .linux))
    #expect(list.machines.map(\.address) == ["100.64.0.2", "192.168.1.9"])
    #expect(list.machines[0].name == "zeta" && list.machines[0].systemName == "Ubuntu")
    #expect(list.machines[1].systemName == "Système non précisé")
    #expect(list.machines[0].isOnTailscale && !list.machines[1].isOnTailscale)
  }

  @Test func namesTheSystemOnlyWhenTheBannerDoes() {
    func name(_ banner: String) -> String { Machine(address: "10.0.0.1", banner: banner, kind: SSHBanner.kind(banner)).systemName }
    #expect(name("SSH-2.0-OpenSSH_9.2p1 Debian-2") == "Debian")
    #expect(name("SSH-2.0-OpenSSH_8.4p1 Raspbian-5") == "Raspberry Pi OS")
    #expect(name("SSH-2.0-Tailscale") == "Linux")
    #expect(name("SSH-2.0-OpenSSH_9.9") == "Système non précisé")
  }

  @Test func findsTheTailscalePageAndNothingElse() {
    #expect(TailscaleLogin.page(in: "Ouvrez\r\n\thttps://login.tailscale.com/a/1a2B3c\r\n")?.absoluteString == "https://login.tailscale.com/a/1a2B3c")
    #expect(TailscaleLogin.page(in: "https://login.tailscale.com/a/") == nil)
    #expect(TailscaleLogin.page(in: "https://login.tailscale.com.exemple.fr/a/x") == nil)
    #expect(TailscaleLogin.page(in: "http://login.tailscale.com/a/x") == nil)
  }
}
