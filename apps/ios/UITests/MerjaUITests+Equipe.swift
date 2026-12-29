import XCTest

extension MerjaUITests {
  /// Une session dans sa propre copie du projet, puis une équipe : ses agents se rangent sous celle qui la dirige.
  func test2Equipe() {
    openDemo()
    open("Dans une copie") {
      let name = self.app.textFields["Nom de la copie, facultatif"]
      self.expect(name, "le nom de la copie")
      name.tap()
      name.typeText("Tarifs hiver")
      self.settle()
      self.shoot("87 dans une copie")
    }
    expect(app.navigationBars.staticTexts["Tarifs hiver"], "la session porte le nom de sa copie")
    app.navigationBars.buttons["Plus"].tap()
    app.buttons["Terminer la session"].tap()
    expect(app.buttons["Terminer et retirer sa copie"], "sa copie peut partir avec elle")
    settle()
    shoot("88 terminer et retirer")
    app.buttons["Terminer et retirer sa copie"].tap()
    expect(app.navigationBars.buttons["Nouvelle session"], "le retour à l'accueil")
    XCTAssertFalse(find("Tarifs hiver").exists, "la session est terminée")

    open("En équipe") {
      self.settle()
      self.shoot("89 en équipe")
    }
    expect(app.navigationBars.buttons["Plus"], "la session de tête")
    let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
    field.tap()
    field.typeText("Refais le site")
    app.buttons["Envoyer"].tap()
    expect(find("« Page des tarifs » a rendu la main"), "celle qui dirige est prévenue", within: 40)
    settle(1.5)
    shoot("90 équipe prévenue")

    app.navigationBars.buttons.element(boundBy: 0).tap()
    settle()
    shoot("91 équipe à l’accueil")
    show("atelier-velo")
    expect(find("équipe de Claude Code"), "l'équipe dans le projet")
    settle()
    shoot("92 équipe dans le projet")
    // Une session y travaille encore : l'agent refuse, et l'écran dit pourquoi.
    let copy = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '/home/demo/copies/'")).firstMatch
    for _ in 0..<8 where !(copy.exists && copy.isHittable) { app.swipeUp() }
    tap({ copy.press(forDuration: 1) }, "le menu de la copie") { app.buttons["Retirer"].exists }
    app.buttons["Retirer"].tap()
    expect(app.buttons["Retirer la copie"], "la confirmation")
    settle()
    shoot("93 retirer une copie")
    app.buttons["Retirer la copie"].tap()
    expect(find("Une session est ouverte dans cette copie"), "le refus expliqué")
    shoot("94 copie gardée")
  }

  /// Un nom donné à une copie se lit sur sa ligne et sur sa session, puis le nom automatique revient.
  func test2NomDeCopie() {
    openDemo()
    show("atelier-velo")
    let copy = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '/home/demo/copies/'")).firstMatch
    for _ in 0..<8 where !(copy.exists && copy.isHittable) { app.swipeUp() }
    tap({ copy.press(forDuration: 1) }, "le menu de la copie") { app.buttons["Nom et note"].exists }
    expect(app.buttons["Nom et note"], "le menu de la copie")
    app.buttons["Nom et note"].tap()
    let field = app.textFields["Nom"]
    expect(field, "le nom à écrire")
    field.tap()
    field.typeText("Vitrine")
    reads(field, "Vitrine", "le nom tapé")
    shoot("95 nom et note")
    app.buttons["Enregistrer"].tap()
    expect(app.staticTexts["Vitrine"], "le nom sur la ligne de la copie")
    shoot("96 copie nommée")
    for _ in 0..<8 where !find("atelier-velo, Vitrine").exists { app.swipeDown() }
    expect(find("atelier-velo, Vitrine"), "le nom sur sa session")
    for _ in 0..<8 where !(copy.exists && copy.isHittable) { app.swipeUp() }
    tap({ copy.press(forDuration: 1) }, "le menu de la copie nommée") { app.buttons["Revenir au nom automatique"].exists }
    app.buttons["Revenir au nom automatique"].tap()
    XCTAssertTrue(app.staticTexts["Vitrine"].waitForNonExistence(timeout: 12 * Self.patience), "le nom automatique")
  }
}
