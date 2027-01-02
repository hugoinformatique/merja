import Testing

@testable import MerjaKit

@Suite struct TongueTests {
  @Test func fillsValuesInOrderOrByPlace() {
    #expect(Phrase.fill("%@ sur %@", ["2", "5"]) == "2 sur 5")
    #expect(Phrase.fill("%2$@ of %1$@", ["a", "b"]) == "b of a")
    #expect(Phrase.fill("100 % de %@, 5%", ["rien"]) == "100 % de rien, 5%")
    // Une valeur qui contient le signe n'est pas relue.
    #expect(Phrase.fill("%@ et %@", ["%@", "b"]) == "%@ et b")
  }

  @Test func frenchIsTheTextOfTheCode() {
    let name = "vps"
    #expect(tr("Revenir à \(name)") == "Revenir à vps")
    #expect(tr(0, one: "\(0) fichier", many: "\(0) fichiers") == "0 fichier")
    #expect(tr(2, one: "\(2) fichier", many: "\(2) fichiers") == "2 fichiers")
  }

  @Test func englishComesFromItsTable() {
    Tongue.$forced.withValue(.en) {
      #expect(Format.plural(0, "session", "sessions") == "0 sessions")
      #expect(Format.plural(1, "session", "sessions") == "1 session")
    }
  }
}
