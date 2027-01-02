/// Poids de départ de la visite : chiffres inventés, coupures tenues le temps de la visite.
struct DemoWeight {
  var measured: Int?
  private var mcp: Set<String> = []
  private var skills: Set<String> = []

  private static let servers = [("github", 5200, 9), ("figma", 3400, 0), ("notes", 410, 2)]
  private static var listed: [(String, Int)] {
    [(tr("deploiement"), 260), (tr("maquette"), 190), (tr("relecture"), 170), (tr("traduction"), 120), (tr("accessibilite"), 110), (tr("images"), 95), (tr("tableaux"), 90), (tr("courriels"), 85), (tr("statistiques"), 80), (tr("notes-de-version"), 70)]
  }
  private static let sessions = 12

  mutating func cut(_ cuts: SetCuts, _ now: Int) { (mcp, skills, measured) = (Set(cuts.mcp), Set(cuts.skills), now) }

  func read(_ now: Int) -> Weight {
    func known(_ tokens: Int) -> WeightAmount { WeightAmount(source: .measured, tokens: tokens) }
    guard let measured else { return Weight(accountId: "claude", parts: [], state: .missing, tool: "claude") }
    let own = Self.servers.map { name, tokens, used in
      WeightItem(advice: used == 0 ? .neverUsed : nil, amount: known(tokens), canCut: true, name: name, off: mcp.contains(name), used: used)
    }
    let mine = Self.listed.map { name, tokens in WeightItem(amount: known(tokens), canCut: true, name: name, off: skills.contains(name)) }
    func part(_ kind: WeightKind, _ items: [WeightItem]) -> WeightPart {
      WeightPart(amount: known(items.filter { !$0.off }.compactMap { $0.amount?.tokens }.reduce(0, +)), items: items, kind: kind)
    }
    let guide = WeightItem(amount: known(640), canCut: false, name: "CLAUDE.md", off: false, path: "/home/demo/projets/atelier-velo/CLAUDE.md")
    let parts = [
      WeightPart(amount: known(3100), items: [], kind: .system), WeightPart(amount: known(9800), items: [], kind: .tools),
      part(.instructions, [guide]), part(.skills, mine), part(.mcp, own),
      WeightPart(amount: WeightAmount(source: .estimated, tokens: 5400), items: [], kind: .other),
    ]
    let total = parts.compactMap { $0.amount?.tokens }.reduce(0, +)
    let whole = WeightAmount(source: mcp.isEmpty && skills.isEmpty ? .measured : .estimated, tokens: total)
    return Weight(accountId: "claude", measuredAtMs: measured, parts: parts, sessions: Self.sessions, state: now - measured < 1500 ? .measuring : .ready, tool: "claude", total: whole)
  }
}
