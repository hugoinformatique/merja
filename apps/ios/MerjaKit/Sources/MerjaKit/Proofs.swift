/// La preuve de fin mise en mots. Les mêmes que sur le Mac.
public enum ProofWords {
  public static var title: String { tr("Contrôles") }
  public static var run: String { tr("Lancer les contrôles") }

  /// Un état qu'un agent plus récent ajouterait n'est jamais lu comme un succès.
  /// Une phrase entière par cas : l'accord change d'une langue à l'autre.
  public static func words(_ proof: Proof) -> String {
    switch proof.kind {
    case .tests:
      switch proof.state {
      case .passed: proof.partial ? tr("Une partie des tests réussie") : tr("Tests réussis")
      case .failed: tr("Tests échoués")
      case .notRun: tr("Tests pas lancés")
      case .unconfirmed, .unknown: tr("Tests non confirmés")
      case .running: tr("Tests en cours")
      case .stale: tr("Tests à relancer")
      }
    case .types:
      switch proof.state {
      case .passed: proof.partial ? tr("Une partie des types réussie") : tr("Types réussis")
      case .failed: tr("Types échoués")
      case .notRun: tr("Types pas lancés")
      case .unconfirmed, .unknown: tr("Types non confirmés")
      case .running: tr("Types en cours")
      case .stale: tr("Types à relancer")
      }
    case .lint:
      switch proof.state {
      case .passed: proof.partial ? tr("Lint réussi en partie") : tr("Lint réussi")
      case .failed: tr("Lint échoué")
      case .notRun: tr("Lint pas lancé")
      case .unconfirmed, .unknown: tr("Lint non confirmé")
      case .running: tr("Lint en cours")
      case .stale: tr("Lint à relancer")
      }
    case .build:
      switch proof.state {
      case .passed: proof.partial ? tr("Build réussi en partie") : tr("Build réussi")
      case .failed: tr("Build échoué")
      case .notRun: tr("Build pas lancé")
      case .unconfirmed, .unknown: tr("Build non confirmé")
      case .running: tr("Build en cours")
      case .stale: tr("Build à relancer")
      }
    case .unknown:
      switch proof.state {
      case .passed: proof.partial ? tr("Contrôle réussi en partie") : tr("Contrôle réussi")
      case .failed: tr("Contrôle échoué")
      case .notRun: tr("Contrôle pas lancé")
      case .unconfirmed, .unknown: tr("Contrôle non confirmé")
      case .running: tr("Contrôle en cours")
      case .stale: tr("Contrôle à relancer")
      }
    }
  }

  /// Ce que le détail ajoute.
  public static func note(_ proof: Proof) -> String? {
    switch proof.state {
    case .stale: tr("Code modifié depuis")
    case .unconfirmed: proof.label == nil ? tr("Peut-être lancé par un script ou un sous-agent") : tr("Lancé, mais rien ne prouve son résultat")
    case .unknown: tr("Mettez Merja à jour pour lire ce résultat")
    case .passed, .failed, .notRun, .running: nil
    }
  }

  public static func counts(_ proof: Proof) -> String? {
    var said: [String] = []
    if let passed = proof.passed { said.append(Format.plural(passed, "réussi", "réussis")) }
    if let failed = proof.failed, failed > 0 { said.append(Format.plural(failed, "échoué", "échoués")) }
    if let skipped = proof.skipped, skipped > 0 { said.append(Format.plural(skipped, "ignoré", "ignorés")) }
    return said.isEmpty ? nil : said.joined(separator: ", ")
  }

  /// La ligne entière, lue d'un trait.
  public static func spoken(_ items: [Proof]) -> String { tr("Preuve de fin : \(items.map(words).joined(separator: ", "))") }

  /// Il reste quelque chose à demander à l'outil.
  public static func runnable(_ items: [Proof]) -> Bool { items.contains { [.notRun, .stale, .unconfirmed].contains($0.state) } }
}

extension MerjaAPI {
  /// Vide avec un agent trop ancien, et quand la lecture manque : rien ne s'affiche.
  public func proven(_ id: String, capable: Bool) async -> [Proof] {
    guard capable else { return [] }
    return (try? await proofs(id).items) ?? []
  }

  /// `nil` : il n'y avait plus rien à lancer, la liste est à relire.
  public func checking(_ id: String) async throws -> Queue? {
    do { return try await runProofs(id) } catch let failure as Failure where failure.code == "nothing_to_run" { return nil }
  }
}
