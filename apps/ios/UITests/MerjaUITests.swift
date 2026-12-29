import XCTest

/// Parcourt l'app dans un simulateur, sur la démonstration puis sur un serveur au certificat épinglé.
/// Chaque étape laisse une capture : les textes se vérifient ici, l'allure se juge à l'œil.
@MainActor final class MerjaUITests: XCTestCase {
  let app = XCUIApplication()
  let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

  override func setUp() async throws {
    continueAfterFailure = false
    app.launchArguments = ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
    app.launchEnvironment["MERJA_TRY"] = "1"
  }

  func shoot(_ name: String) {
    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    (picture.name, picture.lifetime) = (name, .keepAlways)
    add(picture)
  }

  func settle(_ seconds: TimeInterval = 0.9) { Thread.sleep(forTimeInterval: seconds) }

  /// Un élément dont le texte contient ces mots, quel que soit son type.
  func find(_ words: String, in root: XCUIElement? = nil) -> XCUIElement {
    (root ?? app).descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", words)).firstMatch
  }

  /// Un Mac de GitHub débordé fige l'app jusqu'à quinze secondes : `try.sh` y allonge les attentes. Une étape plus
  /// lente que prévu n'échoue pas, mais se signale (« LENT ») : l'essai juge ce qui s'affiche, le journal dit en combien de temps.
  static let patience = ProcessInfo.processInfo.environment["MERJA_PATIENCE"].flatMap(Double.init) ?? 1

  func expect(_ element: XCUIElement, _ why: String, within seconds: TimeInterval = 12, line: UInt = #line) {
    let from = Date.now
    if element.waitForExistence(timeout: seconds * Self.patience) {
      let spent = Date.now.timeIntervalSince(from)
      if spent > seconds { print("LENT \(name) : \(why), \(Int(spent)) s au lieu de \(Int(seconds))") }
      return
    }
    shoot("ECHEC \(why)")
    XCTFail("\(why)\n\(app.debugDescription.prefix(6000))", line: line)
  }

  /// Sur un Mac débordé, le simulateur perd parfois un appui ou un glissement : l'app n'en voit rien. Un second suffit, et le journal
  /// le dit (« APPUI PERDU ») : répété au même endroit, c'est l'app qu'il faut regarder.
  func tap(_ press: () -> Void, _ why: String, until isDone: () -> Bool) {
    press()
    let limit = Date.now.addingTimeInterval(3 * Self.patience)
    while !isDone(), Date.now < limit { settle(0.5) }
    guard !isDone() else { return }
    print("APPUI PERDU \(name) : \(why)")
    press()
  }

  /// Sur ce même Mac, un texte tapé arrive après coup : attendre qu'il soit là avant de toucher autre chose.
  func reads(_ element: XCUIElement, _ value: String, _ why: String, line: UInt = #line) {
    let limit = Date.now.addingTimeInterval(12 * Self.patience)
    while element.value as? String != value, Date.now < limit { settle(0.3) }
    XCTAssertEqual(element.value as? String, value, why, line: line)
  }

  /// La première ouverture : l'app vient d'être installée.
  static var opened: Date?

  func openDemo() {
    app.launch()
    Self.opened = Self.opened ?? .now
    let demo = app.buttons["Essayer la démonstration"]
    let inside = app.navigationBars.buttons["Nouvelle session"]
    let limit = Date.now.addingTimeInterval(8 * Self.patience)
    while !demo.exists, !inside.exists, Date.now < limit { settle(0.5) }
    if demo.exists {
      shoot("01 accueil")
      demo.tap()
    }
    expect(app.navigationBars.buttons["Nouvelle session"], "la démonstration s'ouvre")
    settle(1.5)
  }

  func show(_ project: String) {
    app.tabBars.buttons["Projets"].tap()
    // Déjà ouverte : ses sessions portent aussi le nom du projet.
    if app.navigationBars[project].waitForExistence(timeout: 1) { return }
    let row = app.cells.containing(NSPredicate(format: "label CONTAINS %@", project)).firstMatch
    if row.waitForExistence(timeout: 4) { row.tap() }
  }

  /// Ouvre une session depuis la page du projet, avec cette façon de travailler.
  func open(_ place: String, _ fill: () -> Void) {
    show("atelier-velo")
    let new = app.navigationBars.buttons["Nouvelle session ici"]
    expect(new, "la page du projet")
    new.tap()
    let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Façon de travailler'")).firstMatch
    // Le clavier et la liste des comptes peuvent repousser ce choix, pas encore dessiné.
    for _ in 0..<4 where !(choice.waitForExistence(timeout: 2) && choice.isHittable) { app.swipeUp() }
    expect(choice, "la façon de travailler")
    choice.tap()
    app.buttons[place].tap()
    fill()
    app.navigationBars.buttons["Lancer"].tap()
    settle(1.5)
  }

  func audit(_ screen: String) {
    try? app.performAccessibilityAudit { issue in
      print("AUDIT \(screen) : \(issue.compactDescription) | \(issue.element?.label.prefix(80) ?? "sans élément") | \(issue.element?.frame ?? .zero)")
      return true
    }
  }

  /// Photographie chaque format de widget dans la galerie d'iOS.
  func gallery(_ first: Int) throws {
    XCUIDevice.shared.press(.home)
    // Juste après une liaison, un premier appui peut se perdre.
    if !app.wait(for: .runningBackground, timeout: 3) { XCUIDevice.shared.press(.home) }
    settle(1.5)
    let edit = home.buttons["Edit"]
    tap({ home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 2) }, "l'écran d'accueil se modifie") { edit.exists }
    guard edit.waitForExistence(timeout: 5) else { shoot("ECHEC édition"); throw XCTSkip("L'écran d'accueil a changé") }
    let add = home.buttons["Add Widget"].firstMatch
    tap({ edit.tap() }, "le menu de l'écran d'accueil") { add.exists }
    add.tap()
    settle(2)
    let search = home.searchFields.firstMatch
    guard search.waitForExistence(timeout: 5) else { shoot("ECHEC galerie"); throw XCTSkip("La galerie a changé") }
    search.tap()
    search.typeText("Merja")
    settle(2)
    home.descendants(matching: .any).matching(NSPredicate(format: "label == 'Merja' AND (elementType == 9 OR elementType == 75 OR elementType == 48)")).allElementsBoundByIndex.last?
      .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    settle(2)
    for page in first..<first + 4 {
      shoot("\(page) widget")
      home.swipeLeft()
      settle(1.2)
    }
  }
}
