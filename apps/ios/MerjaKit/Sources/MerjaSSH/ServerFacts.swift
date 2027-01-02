import Foundation
import MerjaKit

/// État du serveur, relevé en une commande qui ne modifie rien. Le script suit `facts.rs` de l'app Mac.
public struct ServerFacts: Equatable, Sendable {
  public enum Note: Hashable, Sendable {
    case root, noSystemd, gitMissing, lowMemory, lowDisk, alreadyInstalled, tailscaleMissing, tailscaleDown, lingerOff
  }

  /// Vide : ce n'est pas un Linux.
  public var arch: String
  public var host: String
  public var user: String
  public var root: Bool
  public var home: String
  public var distro: String?
  public var memoryMB: Int?
  public var diskFreeMB: Int?
  public var systemd: Bool
  public var linger: Bool?
  public var tmux: String?
  public var git: String?
  public var sudo: Bool
  public var tailscale: Bool
  public var tailscaleIPs: [String]
  /// Un agent Merja est déjà installé, même sous un ancien nom.
  public var agent: Bool
  public var curl: Bool
  public var wget: Bool
  public var b2sum: Bool

  public var notes: Set<Note> {
    var notes: Set<Note> = []
    if root { notes.insert(.root) }
    if !systemd { notes.insert(.noSystemd) }
    if git == nil { notes.insert(.gitMissing) }
    // Mémoire conseillée par Anthropic pour Claude Code.
    if let memoryMB, memoryMB < 3800 { notes.insert(.lowMemory) }
    if let diskFreeMB, diskFreeMB < 200 { notes.insert(.lowDisk) }
    if agent { notes.insert(.alreadyInstalled) }
    if !tailscale { notes.insert(.tailscaleMissing) } else if tailscaleIPs.isEmpty { notes.insert(.tailscaleDown) }
    if systemd && linger == false { notes.insert(.lingerOff) }
    return notes
  }

  static let script = """
    v() { printf 'merja:%s=%s\\n' "$1" "$2"; }
    v os "$(uname -s)"; v arch "$(uname -m)"; v host "$(uname -n)"
    v user "$(id -un)"; v uid "$(id -u)"; v home "$HOME"
    v distro "$(. /etc/os-release 2>/dev/null; printf %s "$PRETTY_NAME")"
    v memory_kb "$(awk '/^MemTotal/{print $2}' /proc/meminfo 2>/dev/null)"
    v disk_kb "$(df -Pk "$HOME" 2>/dev/null | awk 'NR==2{print $4}')"
    : "${XDG_RUNTIME_DIR:=/run/user/$(id -u)}"; export XDG_RUNTIME_DIR
    systemctl --user show-environment >/dev/null 2>&1 && v systemd yes
    v linger "$(loginctl show-user "$(id -u)" --property=Linger --value 2>/dev/null)"
    v tmux "$(tmux -V 2>/dev/null)"; v git "$(git --version 2>/dev/null)"
    id -nG 2>/dev/null | tr ' ' '\\n' | grep -qxE 'sudo|wheel|admin' && v sudo yes
    if command -v tailscale >/dev/null 2>&1; then
      v tailscale yes; v tailscale_ips "$(tailscale ip 2>/dev/null | tr '\\n' ' ')"
    fi
    for agent in "$HOME"/.local/bin/*-agent; do
      name=${agent##*/}; name=${name%-agent}
      [ -x "$agent" ] && [ -d "$HOME/.local/share/$name/versions" ] && [ -f "$HOME/.config/$name/devices.json" ] && v agent yes
    done
    for tool in curl wget b2sum; do command -v "$tool" >/dev/null 2>&1 && v "$tool" yes; done
    v end yes
    """ // fr : script lancé sur le serveur

  /// `nil` si le script n'est pas allé au bout : compte sans shell, par exemple.
  public init?(_ text: String) {
    var values: [Substring: String] = [:]
    // Le préfixe écarte ce que le profil de l'utilisateur affiche parfois à la connexion.
    for line in text.split(whereSeparator: \.isNewline) where line.hasPrefix("merja:") {
      guard let equal = line.firstIndex(of: "=") else { continue }
      let value = line[line.index(after: equal)...].trimmingCharacters(in: .whitespaces)
      if !value.isEmpty { values[line[..<equal].dropFirst(6)] = value }
    }
    guard values["end"] != nil, let home = values["home"] else { return nil }
    func yes(_ name: Substring) -> Bool { values[name] != nil }
    func megabytes(_ name: Substring) -> Int? { values[name].flatMap { Int($0) }.map { $0 / 1024 } }
    arch = values["os"] == "Linux" ? values["arch"] ?? "" : ""
    host = values["host"] ?? ""
    user = values["user"] ?? ""
    root = values["uid"] == "0"
    self.home = home
    distro = values["distro"]
    memoryMB = megabytes("memory_kb")
    diskFreeMB = megabytes("disk_kb")
    systemd = yes("systemd")
    linger = values["linger"].map { $0 == "yes" }
    tmux = values["tmux"]
    git = values["git"]
    sudo = yes("sudo")
    tailscale = yes("tailscale")
    tailscaleIPs = (values["tailscale_ips"] ?? "").split(separator: " ").map(String.init).filter {
      Doorstep.isTailscale($0) || $0.lowercased().hasPrefix("fd7a:115c:a1e0:")
    }
    agent = yes("agent")
    curl = yes("curl")
    wget = yes("wget")
    b2sum = yes("b2sum")
  }
}
