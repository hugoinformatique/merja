import Foundation

/// Fichiers joints à un message, hors images qui suivent leur propre chemin.
public enum Attached {
  public static let largest = 100 << 20
  public static let most = 10

  /// Les images que l'iPhone sait préparer. Le reste, SVG compris, part comme un fichier.
  public static func isImage(_ name: String) -> Bool {
    let parts = name.split(separator: ".")
    guard parts.count > 1, let end = parts.last else { return false }
    return ["png", "jpg", "jpeg", "gif", "heic", "heif", "webp"].contains(end.lowercased())
  }

  /// Avant de lire le fichier : une taille inconnue est laissée au serveur.
  public static func check(size: Int?, already: Int) throws {
    if already >= most { throw Failure("too_many_files") }
    if let size, size > largest { throw Failure("file_too_large") }
  }

  /// Un fichier d'un message envoyé.
  public struct Sent: Hashable, Sendable {
    public var name: String
    /// Le serveur a posé son texte à côté de lui.
    public var extracted: Bool

    public init(name: String, extracted: Bool = false) {
      self.name = name
      self.extracted = extracted
    }
  }

  /// Ce que l'agent écrit après le chemin d'un PDF dont il a extrait le texte. Une conversation garde la langue du jour où elle a été
  /// écrite : toutes se lisent, quelle que soit celle de l'app.
  static let original = [" (original, seulement si le texte ne suffit pas)", " (original, only if the text is not enough)"] // fr : écrit par l’agent dans le message, relu ici
  /// De même après un PDF sans texte.
  static let unread = [" (aucun texte à extraire, à ouvrir tel quel)", " (no text to extract, open it as is)"] // fr : écrit par l’agent dans le message, relu ici
  /// Ce qu'il écrit quand le message n'est fait que de fichiers.
  static let alone = ["Fichier joint :", "Fichiers joints :", "Attached file:", "Attached files:"] // fr : annonce écrite par l’agent, relue ici

  /// Sépare d'un message les chemins que l'agent a ajoutés à la fin : `…/files/<session>/<32 hexa>/<nom>`.
  public static func sent(_ text: String) -> (text: String, files: [Sent]) {
    var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var found: [(path: String, name: String)] = []
    while let last = lines.last {
      let told = (original + unread).first { last.hasSuffix($0) }
      let line = String(last.dropLast(told?.count ?? 0))
      guard let name = name(of: line) else { break }
      found.insert((line, name), at: 0)
      lines.removeLast()
    }
    // L'agent annonce les fichiers d'un message sans texte : l'annonce ne se répète pas.
    if !found.isEmpty, let last = lines.last, alone.contains(last) { lines.removeLast() }
    // Chaque envoi a son dossier : un `.md` joint par l'utilisateur n'est jamais à côté d'un autre.
    let paths = Set(found.map(\.path))
    let files = found
      .filter { !($0.path.hasSuffix(".md") && paths.contains(String($0.path.dropLast(3)))) }
      .map { Sent(name: $0.name, extracted: paths.contains($0.path + ".md")) }
    return (lines.joined(separator: "\n"), files)
  }

  private static func name(of line: String) -> String? {
    let parts = line.split(separator: "/", omittingEmptySubsequences: false)
    guard line.hasPrefix("/"), parts.count >= 5, parts[parts.count - 4] == "files", !parts[parts.count - 3].isEmpty else { return nil }
    let id = parts[parts.count - 2]
    guard id.count == 32, id.allSatisfy(\.isHexDigit), let name = parts.last, !name.isEmpty else { return nil }
    return String(name)
  }
}

extension LiveAskContent {
  /// Une autorisation sans aucune réponse à choisir : elle se règle au terminal.
  public var hasNothingToPick: Bool { isApproval && choices.isEmpty }
}
