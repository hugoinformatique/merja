import Foundation
import MerjaKit
import Security

/// Un serveur relié à cet iPhone. `id` est l'identifiant que l'agent a donné à l'appareil.
nonisolated struct Server: Codable, Hashable, Sendable, Identifiable {
  var id: String
  var name: String
  var host: String
  var port: Int
  var fingerprint: String

  static let demo = Server(id: "demo", name: tr("Démonstration"), host: "", port: 0, fingerprint: "")
  var isDemo: Bool { id == Self.demo.id }
}

nonisolated struct Secrets: Codable, Sendable {
  var token: String
  /// Clé AES connue de l'iPhone et du serveur seulement. Elle ouvre ce qu'Apple transporte.
  var sealKey: String
}

/// Ce que l'app, l'île et les notifications partagent. Les secrets restent dans le Trousseau, sur cet
/// iPhone seulement ; le reste est dans les réglages du groupe.
nonisolated enum Vault {
  static let group = Bundle.main.object(forInfoDictionaryKey: "MerjaGroup") as? String ?? "group.fr.hugoinformatique.merja.ios"
  static var shared: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

  private static let serversKey = "servers"
  private static let service = "merja.server"

  static var servers: [Server] {
    get { shared.data(forKey: serversKey).flatMap { try? JSONDecoder().decode([Server].self, from: $0) } ?? [] }
    set { shared.set(try? JSONEncoder().encode(newValue), forKey: serversKey) }
  }

  /// La démonstration repart de zéro à chaque ouverture, ses brouillons aussi.
  static func forgetDemo() {
    for key in shared.dictionaryRepresentation().keys where key.hasPrefix("draft.demo-") || key == "panes.demo" || key == "folders.demo" || key == "voiceConsent.demo" { shared.removeObject(forKey: key) }
  }

  static func server(_ id: String) -> Server? { id == Server.demo.id ? .demo : servers.first { $0.id == id } }

  static func add(_ server: Server, _ secrets: Secrets) throws {
    try write(secrets, server.id)
    keepSealCopy(server.id, secrets.sealKey)
    servers = servers.filter { $0.id != server.id } + [server]
  }

  static func remove(_ id: String) {
    servers.removeAll { $0.id == id }
    if let copy = sealCopy(id) { try? FileManager.default.removeItem(at: copy) }
    #if targetEnvironment(simulator)
    shared.removeObject(forKey: "secret.\(id)")
    #else
    SecItemDelete(query(id) as CFDictionary)
    #endif
  }

  static func secrets(_ id: String) -> Secrets? { lookup(id).secrets }

  /// Les secrets, et ce que le Trousseau a répondu quand il n'en donne pas.
  private static func lookup(_ id: String) -> (secrets: Secrets?, status: OSStatus) {
    #if targetEnvironment(simulator)
    // Sans signature, le simulateur ne partage pas le Trousseau entre l'app et ses extensions.
    let data = shared.data(forKey: "secret.\(id)")
    let status = data == nil ? errSecItemNotFound : errSecSuccess
    #else
    var search = query(id)
    search[kSecReturnData] = true
    var found: CFTypeRef?
    let status = SecItemCopyMatching(search as CFDictionary, &found)
    let data = status == errSecSuccess ? found as? Data : nil
    #endif
    return (data.flatMap { try? JSONDecoder().decode(Secrets.self, from: $0) }, status)
  }

  static func seal(_ id: String) -> Seal? {
    if id == Server.demo.id { return Seal(base64: demoKey) }
    return secrets(id).flatMap { Seal(base64: $0.sealKey) } ?? copiedSeal(id)
  }

  // MARK: Copie de secours de la clé de scellement

  /// La clé de scellement seule, jamais le jeton d'accès, pour une extension à qui le Trousseau ne répond pas.
  private static func sealCopy(_ id: String) -> URL? {
    // L'identifiant vient du serveur et nomme un fichier.
    guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
      let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    else { return nil }
    return folder.appending(path: "seal/\(id).key")
  }

  private static func copiedSeal(_ id: String) -> Seal? {
    sealCopy(id).flatMap { try? String(contentsOf: $0, encoding: .utf8) }.flatMap { Seal(base64: $0) }
  }

  private static func keepSealCopy(_ id: String, _ key: String) {
    guard var file = sealCopy(id) else { return }
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    // Lisible téléphone verrouillé, une fois déverrouillé depuis son démarrage.
    guard (try? Data(key.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return }
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? file.setResourceValues(values)
  }

  /// Au lancement : les serveurs reliés avant que la copie existe.
  static func keepSealCopies() {
    for server in servers { if let secrets = secrets(server.id) { keepSealCopy(server.id, secrets.sealKey) } }
  }

  // MARK: Ouverture d'un contenu scellé

  /// Ouvre ce que l'agent a scellé, avec la clé du Trousseau puis avec sa copie. Une extension note par où elle
  /// est passée : l'app l'affiche dans « Envois du serveur ».
  static func open(_ id: String, _ sealed: String) -> Result<Live, Unreadable> {
    var keys: [(source: String, seal: Seal)] = []
    var status = errSecSuccess
    if id == Server.demo.id {
      if let seal = Seal(base64: demoKey) { keys.append((tr("Démonstration"), seal)) }
    } else {
      let found = lookup(id)
      status = found.status
      if let seal = found.secrets.flatMap({ Seal(base64: $0.sealKey) }) { keys.append((tr("Clé lue dans le Trousseau"), seal)) }
      if let seal = copiedSeal(id) { keys.append((tr("Clé lue dans la copie de secours (Trousseau : \(status))"), seal)) }
    }
    func told(_ trail: String, _ result: Result<Live, Unreadable>) -> Result<Live, Unreadable> {
      if Bundle.main.bundlePath.hasSuffix(".appex") {
        shared.set(trail, forKey: sealTrailKey)
        shared.set(Int(Date.now.timeIntervalSince1970), forKey: sealTrailAtKey)
      }
      return result
    }
    func fail(_ why: Unreadable) -> Result<Live, Unreadable> { told(why.trail, .failure(why)) }
    if keys.isEmpty { return fail(.noKey(status)) }
    // Un sceau AES-GCM pèse au moins son nonce et son étiquette.
    guard let bytes = Data(base64Encoded: sealed), bytes.count >= 28 else { return fail(.badFormat) }
    for key in keys {
      guard let data: Data = try? key.seal.open(sealed) else { continue }
      guard let live = try? MerjaAPI.decode(Live.self, from: data) else { return fail(.badFormat) }
      return told(key.source, .success(live))
    }
    return fail(.otherKey)
  }

  static let sealTrailKey = "sealTrail"
  static let sealTrailAtKey = "sealTrailAt"

  /// La démonstration n'a rien à cacher : sa clé n'ouvre que ses propres données inventées.
  private static let demoKey = Data(repeating: 7, count: 32).base64EncodedString()

  /// Sans nom de service : une version précédente en écrivait un autre, et l'identifiant du serveur suffit.
  private static func query(_ id: String) -> [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword, kSecAttrAccount: id,
      // Un groupe d'apps sert aussi de groupe de Trousseau.
      kSecAttrAccessGroup: group, kSecUseDataProtectionKeychain: true,
    ]
  }

  private static func write(_ secrets: Secrets, _ id: String) throws {
    let data = try JSONEncoder().encode(secrets)
    #if targetEnvironment(simulator)
    shared.set(data, forKey: "secret.\(id)")
    #else
    SecItemDelete(query(id) as CFDictionary)
    var item = query(id)
    item[kSecAttrService] = service
    item[kSecValueData] = data
    // L'île et les notifications se lisent téléphone verrouillé, une fois déverrouillé depuis son démarrage.
    item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else { throw Failure("vault_failed", detail: tr("Trousseau : \(status)")) }
    #endif
  }
}

/// Pourquoi un contenu scellé ne s'ouvre pas.
nonisolated enum Unreadable: Error, Equatable {
  /// Avec la réponse du Trousseau.
  case noKey(OSStatus)
  case otherKey
  case badFormat

  /// Sur l'île et sous une notification : quoi faire, puis la raison.
  var words: String {
    switch self {
    case .noKey(let status): tr("Ouvrez Merja : clé absente (\(status))")
    case .otherKey: tr("Ouvrez Merja : clé périmée")
    case .badFormat: tr("Mettez Merja à jour : contenu illisible")
    }
  }

  var trail: String {
    switch self {
    case .noKey(let status): tr("Clé introuvable (Trousseau : \(status))")
    case .otherKey: tr("Contenu scellé avec une autre clé")
    case .badFormat: "Contenu au format illisible"
    }
  }
}

/// L'accès à un serveur, le même dans l'app, un bouton de l'île ou un widget.
nonisolated enum Access {
  static let demo = DemoServer(folder: Bundle.main.url(forResource: "Demo", withExtension: nil) ?? Bundle.main.bundleURL)

  static func api(_ server: Server, connections: Int = 6) -> MerjaAPI? {
    if server.isDemo { return MerjaAPI(demo) }
    guard let secrets = Vault.secrets(server.id) else { return nil }
    return MerjaAPI(PinnedWire(host: server.host, port: server.port, fingerprint: server.fingerprint, token: secrets.token, connections: connections))
  }

  static func api(_ id: String) -> MerjaAPI? { Vault.server(id).flatMap { api($0) } }
}

/// Choix de l'utilisateur, lus aussi par les extensions.
nonisolated enum Choice {
  static let island = "island"
  static let faceForApproval = "faceForApproval"
  static let current = "currentServer"
  static let asks = "notifyAsks"
  static let done = "notifyDone"
  static let limits = "notifyLimits"
  /// Les sons choisis (`SoundSettings`).
  static let sounds = "sounds"

  /// Face ID ne se demande que dans l'app : l'île, les widgets et les notifications n'autorisent alors rien.
  static var asksFace: Bool { isOn(faceForApproval, default: false) }

  static func isOn(_ key: String, default value: Bool = true) -> Bool {
    Vault.shared.object(forKey: key) == nil ? value : Vault.shared.bool(forKey: key)
  }
}
