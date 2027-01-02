import Foundation

/// Ce que l'utilisateur tape pour désigner un serveur : `adresse`, `nom`, `utilisateur@adresse`, `adresse:port`.
/// Tout ce qui n'est pas un nom ou une adresse IPv4 ordinaire est refusé.
public struct ServerPlace: Hashable, Sendable {
  public var user: String?
  public var host: String
  public var port: Int

  public init?(_ text: String) {
    var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
    var user: String?
    if let at = rest.firstIndex(of: "@") {
      let name = String(rest[..<at])
      guard Self.isUser(name) else { return nil }
      (user, rest) = (name, rest[rest.index(after: at)...])
    }
    var port = 22
    if let colon = rest.firstIndex(of: ":") {
      let digits = rest[rest.index(after: colon)...]
      guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(digits), (1...65_535).contains(number)
      else { return nil }
      (port, rest) = (number, rest[..<colon])
    }
    let host = String(rest)
    guard Self.isHost(host) else { return nil }
    (self.user, self.host, self.port) = (user, host, port)
  }

  public static func isUser(_ text: String) -> Bool { isWord(text, allowing: "._-") && text.count <= 64 }

  private static func isHost(_ text: String) -> Bool {
    guard isWord(text, allowing: ".-"), text.count <= 253, !text.contains("..") else { return false }
    // Des chiffres et des points seulement : une adresse, complète ou rien.
    return text.allSatisfy { $0.isNumber || $0 == "." } ? PairingLink.isAddress(text) : true
  }

  /// Lettres et chiffres ASCII, plus ces signes. Jamais un tiret en tête : une commande le lirait comme une option.
  private static func isWord(_ text: String, allowing signs: String) -> Bool {
    guard let first = text.first, first != "-", first != "." else { return false }
    return text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || signs.contains($0)) }
  }
}

/// Les machines proposées : sans doublon d'adresse, les Linux d'abord, puis celles dont on ignore le système.
public struct MachineList: Equatable, Sendable {
  public private(set) var machines: [Machine] = []

  public init() {}

  public mutating func add(_ found: Machine) {
    // Merja ne s'installe que sur Linux.
    guard found.kind == .linux || found.kind == .unknown else { return }
    if let index = machines.firstIndex(where: { $0.id == found.id }) {
      var known = machines[index]
      known.name = known.name ?? found.name
      known.banner = known.banner ?? found.banner
      known.lastSeen = known.lastSeen ?? found.lastSeen
      if found.kind == .linux { known.kind = .linux }
      machines[index] = known
    } else {
      machines.append(found)
    }
    machines.sort {
      let (left, right) = ($0.kind == .linux ? 0 : 1, $1.kind == .linux ? 0 : 1)
      if left != right { return left < right }
      return ($0.name ?? $0.address).localizedStandardCompare($1.name ?? $1.address) == .orderedAscending
    }
  }
}

extension Machine {
  /// Ce que la bannière SSH permet de dire, sans rien supposer.
  public var systemName: String {
    let text = banner?.lowercased() ?? ""
    if text.contains("ubuntu") { return "Ubuntu" }
    if text.contains("raspbian") { return "Raspberry Pi OS" }
    if text.contains("debian") { return "Debian" }
    return kind == .linux ? "Linux" : tr("Système non précisé")
  }

  public var isOnTailscale: Bool { Doorstep.isTailscale(address) }
}

/// Tailscale SSH demande parfois de confirmer dans un navigateur : l'adresse se lit dans ce qu'il affiche.
public enum TailscaleLogin {
  public static func page(in text: String) -> URL? {
    let start = "https://login.tailscale.com/a/"
    guard let found = text.range(of: start, options: .backwards) else { return nil }
    let code = text[found.upperBound...].prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }
    return code.isEmpty ? nil : URL(string: start + code)
  }
}
