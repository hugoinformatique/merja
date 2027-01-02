import XCTest

/// La même app sur un iPhone en anglais : rien n'y reste en français, démonstration comprise.
extension MerjaUITests {
  func test101Anglais() throws {
    app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
    let french = /[éèêàâçùûôîœ«»]|\b(le|les|une|des|est|sont|pas|pour|avec|dans|votre|vos|cette|qui|aucune?|sans)\b/.ignoresCase()
    var left: [String] = []
    /// Tout se relève avant de conclure : un seul passage sur un Mac de GitHub dit tout ce qui manque.
    func read(_ screen: String) throws {
      settle(1.5)
      shoot("anglais \(screen)")
      func walk(_ element: any XCUIElementSnapshot) {
        for text in [element.label, element.value as? String ?? "", element.placeholderValue ?? ""] where text.contains(french) {
          left.append("\(screen) : \(text.prefix(120))")
        }
        element.children.forEach(walk)
      }
      walk(try app.snapshot())
    }

    app.launch()
    let demo = app.buttons["Try the demo"]
    // Une app déjà ouverte par un autre parcours garde sa démonstration.
    if demo.waitForExistence(timeout: 8 * Self.patience) {
      try read("accueil")
      demo.tap()
    }
    expect(app.navigationBars.buttons["New session"], "la démonstration s'ouvre en anglais")
    try read("agents")
    app.navigationBars.buttons["New session"].tap()
    try read("nouvelle session")
    app.navigationBars.buttons["Close"].firstMatch.tap()
    settle()
    for (tab, screen) in [("Projects", "projets"), ("Reviews", "relectures"), ("Usage", "consommation")] {
      app.tabBars.buttons[tab].tap()
      try read(screen)
      guard tab != "Usage" else { continue }
      // Aux relectures, la première rangée choisit entre pull requests et tickets.
      app.cells.element(boundBy: tab == "Reviews" ? 1 : 0).tap()
      try read("\(screen), détail")
      app.swipeUp()
      try read("\(screen), suite")
      app.navigationBars.buttons.element(boundBy: 0).tap()
      settle()
    }
    app.tabBars.buttons["Agents"].tap()
    settle()
    app.navigationBars.buttons["Settings"].tap()
    for page in 1...5 {
      try read("réglages \(page)")
      app.swipeUp()
    }
    XCTAssertEqual(Array(Set(left)).sorted(), [], "du français reste à l'écran")
  }
}
