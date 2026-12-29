import Foundation

/// Une machine trouvée, avant toute connexion authentifiée.
public struct Machine: Hashable, Sendable, Identifiable {
  public enum Kind: Hashable, Sendable {
    case linux, freebsd, windows
    /// Routeur, commutateur ou petit boîtier : Merja ne s'y installe pas.
    case network
    case unknown
  }

  public var address: String
  public var port: Int
  public var name: String?
  /// `nil` : la liste ne vient pas du port SSH.
  public var banner: String?
  public var kind: Kind
  /// Donnée par le compte Tailscale seulement.
  public var lastSeen: Date?
  public var id: String { "\(address):\(port)" }

  public init(address: String, port: Int = 22, name: String? = nil, banner: String? = nil, kind: Kind, lastSeen: Date? = nil) {
    (self.address, self.port, self.name, self.banner, self.kind, self.lastSeen) = (address, port, name, banner, kind, lastSeen)
  }
}

/// La bannière SSH dit parfois le système. Quand elle ne le dit pas, rien n'est supposé.
public enum SSHBanner {
  public static func kind(_ banner: String) -> Machine.Kind {
    guard banner.hasPrefix("SSH-") else { return .unknown }
    let text = banner.lowercased()
    func says(_ words: String...) -> Bool { words.contains { text.contains($0) } }
    if says("openssh_for_windows") { return .windows }
    if says("dropbear", "cisco", "rosssh", "huawei", "comware", "mpssh") { return .network }
    if says("freebsd") { return .freebsd }
    if says("ubuntu", "debian", "raspbian", "tailscale") { return .linux }
    return .unknown
  }
}
