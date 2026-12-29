import XCTest

extension MerjaUITests {
  /// L'écran d'accueil, démonstration quittée. `scene` : le faux monde de la configuration, `nil` pour le vrai.
  private func welcome(_ scene: String?) {
    app.launchEnvironment["MERJA_SETUP"] = scene
    app.launch()
    let settings = app.navigationBars.buttons["Réglages"]
    if settings.waitForExistence(timeout: 6) {
      settings.tap()
      let quit = app.buttons["Quitter la démonstration"]
      expect(quit, "la démonstration se quitte")
      quit.tap()
    }
    expect(app.buttons["Configurer un serveur"], "l'accueil")
  }

  private func row(_ words: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }

  private func reach(_ element: XCUIElement, _ why: String) {
    for _ in 0..<4 {
      if element.waitForExistence(timeout: 2), element.isHittable { break }
      app.swipeUp()
    }
    expect(element, why)
  }

  private func write(_ text: String, in field: XCUIElement, _ why: String) {
    reach(field, why)
    field.tap()
    field.typeText(text)
    // Un retour à la ligne quitte l'écran, le champ avec lui ; un mot de passe ne se relit pas.
    if !text.hasSuffix("\n"), field.elementType == .textField { reads(field, text, why) }
  }

  private func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }

  /// Ferme la configuration. iOS propose, quelques secondes après, de garder un mot de passe resté dans son champ :
  /// sa fenêtre couvrirait l'accueil.
  private func leave(_ secret: String) {
    back()
    app.buttons["Fermer"].firstMatch.tap()
    settle(6)
    XCTAssertTrue(app.buttons["Configurer un serveur"].isHittable, "iOS ne propose pas de garder \(secret)")
  }

  private func start(_ address: String? = nil) {
    // La feuille précédente finit de descendre.
    settle()
    app.buttons["Configurer un serveur"].tap()
    if let address { write("\(address)\n", in: app.textFields["Nom ou adresse IP"], "le champ d'adresse") }
  }

  /// Le parcours entier, sur des serveurs inventés.
  func test92Configurer() {
    welcome("parcours")
    shoot("40 accueil")
    start()
    expect(row("atelier"), "les machines se trouvent")
    settle()
    shoot("41 machines")
    row("atelier").tap()
    write("deploy", in: app.textFields["Utilisateur"], "l'utilisateur")
    let password = app.secureTextFields["Mot de passe"]
    expect(password, "le mot de passe")
    shoot("42 accès")
    write("secret\n", in: password, "le mot de passe")
    expect(find("Disque libre"), "la vérification")
    settle()
    shoot("43 vérification")
    let install = app.buttons["Installer Merja"]
    reach(install, "installer")
    install.tap()
    expect(find("Vérifier la signature"), "les étapes")
    settle(1.5)
    shoot("44 installation")
    expect(find("Votre serveur est prêt"), "la fin", within: 30)
    let allow = home.buttons["Allow"]
    if allow.waitForExistence(timeout: 5) { allow.tap() }
    let agents = app.buttons["Voir mes agents"]
    expect(agents, "la suite")
    settle()
    shoot("45 prêt")
    agents.tap()
    expect(app.navigationBars.buttons["Nouvelle session"], "le serveur est relié")
  }

  /// Ce qui empêche : Tailscale absent, mot de passe refusé, identité changée.
  func test93ConfigurerManque() {
    welcome("manque")
    start()
    expect(find("Connectez Tailscale sur cet iPhone"), "Tailscale manque sur l'iPhone")
    settle()
    shoot("46 sans Tailscale")
    app.buttons["Fermer"].firstMatch.tap()

    start("192.168.1.31")
    write("root", in: app.textFields["Utilisateur"], "l'utilisateur")
    write("faux\n", in: app.secureTextFields["Mot de passe"], "le mot de passe")
    expect(find("Mot de passe refusé"), "le refus")
    settle()
    shoot("47 mot de passe refusé")
    leave("un mot de passe refusé")

    start("192.168.1.32")
    write("root", in: app.textFields["Utilisateur"], "l'utilisateur")
    write("faux\n", in: app.secureTextFields["Mot de passe"], "le mot de passe")
    expect(find("L’identité du serveur a changé"), "l'identité changée")
    XCTAssertFalse(app.buttons["Se connecter"].exists, "on ne continue pas")
    settle()
    shoot("48 identité changée")
    leave("un mot de passe non envoyé")
  }

  /// Un serveur sans mot de passe ni Tailscale : la clé de l'iPhone, puis la commande lancée à la main.
  func test93ConfigurerCle() {
    welcome("manque")
    start()
    expect(row("192.168.1.30"), "le serveur à clé")
    row("192.168.1.30").tap()
    write("root", in: app.textFields["Utilisateur"], "l'utilisateur")
    let added = app.buttons["La clé est ajoutée"]
    reach(added, "la clé de l'iPhone")
    shoot("49 clé")
    added.tap()
    expect(find("Tailscale manque sur le serveur"), "Tailscale manque sur le serveur")
    let terminal = app.buttons["Ouvrir un terminal"]
    reach(terminal, "le terminal")
    shoot("50 Tailscale manque")
    XCTAssertFalse(app.buttons["Installer Merja"].exists && app.buttons["Installer Merja"].isEnabled, "rien ne s'installe sans Tailscale")
    terminal.tap()
    let screen = app.descendants(matching: .any)["terminal"].firstMatch
    expect(screen, "le terminal s'ouvre")
    settle(2)
    screen.tap()
    shoot("51 terminal")
    app.typeText("\n")
    expect(app.buttons["Ouvrir la page de Tailscale"], "l'adresse devient un bouton")
    shoot("52 page de Tailscale")
    back()
    let install = app.buttons["Installer Merja"]
    reach(install, "au retour, le serveur est relu")
    XCTAssertTrue(install.isEnabled)
  }

  /// Le vrai SSH depuis l'app : un sshd lancé par `try.sh`, et un mot de passe faux, qu'il refuse.
  func test94SshReel() throws {
    guard ProcessInfo.processInfo.environment["MERJA_SSH"] != nil else { throw XCTSkip("Pas de sshd") }
    welcome(nil)
    start("100.101.102.103:2222")
    write("merja", in: app.textFields["Utilisateur"], "l'utilisateur")
    let password = app.secureTextFields["Mot de passe"]
    expect(password, "le serveur répond", within: 30)
    write("faux\n", in: password, "le mot de passe")
    expect(find("Mot de passe refusé"), "le serveur refuse", within: 40)
    settle()
    shoot("53 vrai serveur")
  }
}
