import Foundation

/// Ce qui se dit à voix haute, et ce qu'on comprend en retour. Rien ici n'ouvre le micro : du texte en
/// entrée, du texte en sortie.
public enum Spoken {
  /// Un résumé à écouter, et les phrases qui restent à dire si on les demande.
  public struct Speech: Hashable, Sendable {
    public var text: String
    public var rest: [String]
    public init(text: String, rest: [String] = []) { (self.text, self.rest) = (text, rest) }
  }

  public static let limit = 400
  /// Au-delà, une liste s'annonce au lieu de se lire.
  private static let items = 5

  public static func summary(_ markdown: String, limit: Int = limit) -> Speech {
    var hidden = false
    let sentences = read(MarkdownBlock.parse(markdown), &hidden)
    if sentences.isEmpty { return Speech(text: hidden ? tr("La réponse est à lire à l’écran.") : "") }
    return cut(sentences, limit: limit)
  }

  /// Le début, puis la question finale quand il y en a une : c'est elle qui attend une réponse.
  public static func cut(_ sentences: [String], limit: Int = limit) -> Speech {
    let all = sentences.joined(separator: " ")
    guard all.count > limit else { return Speech(text: all) }
    var sentences = sentences
    let last = sentences[sentences.count - 1]
    let question = sentences.count > 1 && (last.hasSuffix("?") || last.hasSuffix("؟")) && last.count <= limit / 2 ? sentences.removeLast() : nil
    let room = limit - (question.map { $0.count + 1 } ?? 0)
    var head: [String] = []
    var size = 0
    while let next = sentences.first, size + next.count <= room {
      size += next.count + 1
      head.append(sentences.removeFirst())
    }
    // Une seule phrase trop longue : coupée entre deux mots, la fin reste à dire.
    if head.isEmpty, let long = sentences.first {
      var end = long.index(long.startIndex, offsetBy: min(room, long.count))
      if end < long.endIndex, let space = long[..<end].lastIndex(of: " ") { end = space }
      head = [String(long[..<end])]
      let left = long[end...].trimmingCharacters(in: .whitespaces)
      sentences.removeFirst()
      if !left.isEmpty { sentences.insert(left, at: 0) }
    }
    if let question { head.append(question) }
    return Speech(text: head.joined(separator: " "), rest: sentences)
  }

  // MARK: Markdown

  private static func read(_ blocks: [MarkdownBlock], _ hidden: inout Bool) -> [String] {
    var out: [String] = []
    for block in blocks {
      switch block {
      case .heading(_, let title): out += sentences(title)
      case .paragraph(let text): out += sentences(text)
      case .quote(let inner): out += read(inner, &hidden)
      case .list(let list):
        let top = list.filter { $0.depth == 0 }
        let kept = top.count > items ? Array(top.prefix(3)) : top
        out += kept.flatMap { sentences($0.text) }
        if top.count > kept.count { out.append(tr("Et \(top.count - kept.count) autres points à l’écran.")) }
      case .code, .table: hidden = true
      case .rule: break
      }
    }
    return out
  }

  /// Une ligne nettoyée, découpée en phrases ponctuées.
  static func sentences(_ text: String) -> [String] {
    var line = plain(text)
    guard line.contains(where: { $0.isLetter || $0.isNumber }) else { return [] }
    // « Voici la commande : » devant un bloc que l'on ne lit pas.
    while let last = line.last, ":;,؛،".contains(last) || last == " " { line.removeLast() }
    if let last = line.last, !".!?…؟".contains(last) { line.append(".") }
    var out: [String] = []
    var current = ""
    var previous: Character = " "
    for character in line {
      if character == " ", ".!?…؟".contains(previous) {
        out.append(current)
        current = ""
      } else {
        current.append(character)
      }
      previous = character
    }
    if !current.isEmpty { out.append(current) }
    return out
  }

  /// Sans les marques, les adresses ni les longs chemins.
  public static func plain(_ text: String) -> String {
    var text = text.replacing("\n", with: " ")
    text = text.replacing(/!\[[^\]]*\]\([^)]*\)/, with: "")
    text = text.replacing(/\[([^\]]*)\]\([^)]*\)/) { String($0.1) }
    text = text.replacing(/<?https?:\/\/[^\s)>\]]*[^\s)>\].,;:!?]>?/, with: tr("un lien"))
    text = text.replacing(/<\/?[a-zA-Z][^>]*>/, with: "")
    text = text.replacing(/`([^`]*)`/) { match in
      let code = String(match.1)
      if code.contains("/"), !code.contains(" ") { return short(code) }
      return code.count > 30 ? tr("une commande") : code
    }
    text = text.replacing(/\*\*|__|~~/, with: "")
    text = text.replacing(/\*(\S(?:[^*]*\S)?)\*/) { String($0.1) }
    text = text.replacing(/(^|[\s(«])_(\S(?:[^_]*\S)?)_/) { String($0.1) + String($0.2) }
    text = text.replacing(/\s*(?:→|->|=>)\s*/, with: Tongue.current == .ar ? "، " : ", ")
    text = String(String.UnicodeScalarView(text.unicodeScalars.filter {
      !$0.properties.isEmojiPresentation && !(0x2600...0x27BF).contains($0.value) && $0.value != 0xFE0F
    }))
    let line = text.split(whereSeparator: \.isWhitespace).map { word in
      // La ponctuation qui suit un chemin reste à sa place.
      var path = Substring(word)
      var tail = ""
      while let last = path.last, ".,;:!?)»،؛؟”".contains(last) { tail.insert(path.removeLast(), at: tail.startIndex) } // fr : ponctuation, guillemet compris
      guard path.count(where: { $0 == "/" }) > 1 || (path.count > 24 && path.contains("/")) else { return String(word) }
      return short(String(path)) + tail
    }.joined(separator: " ")
    // Ce qui a été retiré laisse parfois une espace devant le point.
    return line.replacing(/\s+([.,])(?=\s|$)/) { String($0.1) }
  }

  private static func short(_ path: String) -> String {
    let name = Format.name(of: path)
    return name.count > 30 ? tr("un fichier") : name
  }

  // MARK: Demandes

  public static func question(_ question: ChatQuestion, at index: Int = 0, of count: Int = 1) -> String {
    var lines: [String] = []
    let asked = sentences(question.question).joined(separator: " ")
    lines.append(count > 1 ? tr("Question \(index + 1) sur \(count). \(asked)") : asked)
    for (number, option) in question.options.enumerated() { lines.append(tr("\(number + 1) : \(plain(option.label)).")) }
    if question.multiple { lines.append(tr("Plusieurs réponses possibles.")) }
    if !question.options.isEmpty { lines.append(question.freeText ? tr("Dites un numéro, un choix, ou votre réponse.") : tr("Dites un numéro ou un choix.")) }
    return lines.joined(separator: "\n")
  }

  /// Une autorisation tient en une phrase, et dit toujours qu'elle se donne à l'écran.
  public static func permission(_ content: RequestContent, tool: String) -> String {
    switch content {
    case .approval(let body):
      let subject = body.tool.subject.map { $0.contains(" ") ? $0 : short($0) }
      let named = subject.flatMap { $0.count <= 40 && !$0.contains("\n") ? $0 : nil }
      // Une phrase entière par geste : l'ordre des mots change d'une langue à l'autre.
      switch body.tool.action {
      case .command:
        return named.map { tr("\(tool) demande à lancer la commande \($0), à décider à l’écran.") } ?? tr("\(tool) demande à lancer une commande, à décider à l’écran.")
      case .edit:
        return named.map { tr("\(tool) demande à modifier \($0), à décider à l’écran.") } ?? tr("\(tool) demande à modifier des fichiers, à décider à l’écran.")
      case .read:
        return named.map { tr("\(tool) demande à lire \($0), à décider à l’écran.") } ?? tr("\(tool) demande à lire un fichier, à décider à l’écran.")
      case .web: return tr("\(tool) demande à ouvrir une page web, à décider à l’écran.")
      case .search: return tr("\(tool) demande à lancer une recherche, à décider à l’écran.")
      case .agent: return tr("\(tool) demande à lancer un sous-agent, à décider à l’écran.")
      default: return tr("\(tool) demande à utiliser un outil, à décider à l’écran.")
      }
    case .plan: return tr("\(tool) propose un plan, à décider à l’écran.")
    case .folder(let body): return tr("\(tool) demande à travailler dans le dossier \(short(body.path)), à décider à l’écran.")
    case .questions, .unknown: return tr("\(tool) attend une réponse à l’écran.")
    }
  }

  // MARK: Ce qu'on entend

  /// Les mots, sans accents ni ponctuation. « 9 h » et « 9h » se valent.
  static func words(_ text: String) -> [String] {
    let folded = letters(text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Tongue.current.locale))
    return String(folded.map { $0.isLetter || $0.isNumber ? $0 : " " })
      .replacing(/(\d) h\b/) { "\($0.1)h" }
      .split(separator: " ").map(String.init)
  }

  /// En arabe, la même lettre s'écrit de plusieurs façons selon qui transcrit : avec ou sans hamza, « ة » ou « ه »,
  /// « ى » ou « ي », voyelles marquées ou non.
  private static func letters(_ text: String) -> String {
    guard Tongue.current == .ar else { return text }
    return String(String.UnicodeScalarView(text.decomposedStringWithCanonicalMapping.unicodeScalars.compactMap { letter in
      switch letter.value {
      case 0x0610...0x061A, 0x0640, 0x064B...0x065F, 0x0670: nil
      case 0x0671: "\u{0627}"
      case 0x0629: "\u{0647}"
      case 0x0649: "\u{064A}"
      case 0x0660...0x0669: Unicode.Scalar(letter.value - 0x0660 + 0x30)
      default: letter
      }
    }))
  }

  /// Les commandes vocales sont celles de la langue affichée : la phrase entière, jamais un mot pris au milieu.
  public static func isStop(_ heard: String) -> Bool {
    let commands = switch Tongue.current {
    case .fr: ["stop", "stop stop", "arrete", "arrete toi", "stop merja", "arrete merja"] // fr : commandes vocales
    case .en: ["stop", "stop stop", "stop it", "stop merja", "merja stop"]
    case .ar: ["توقف", "توقف توقف", "قف", "كفى", "اسكت", "ستوب", "توقف ميرجا", "ميرجا توقف"].map { words($0).joined(separator: " ") }
    }
    return commands.contains(words(heard).joined(separator: " "))
  }

  public static func isMore(_ heard: String) -> Bool {
    let commands = switch Tongue.current {
    case .fr: ["suite", "la suite", "lis la suite", "continue", "continuer"] // fr : commandes vocales
    case .en: ["more", "read more", "read the rest", "continue", "go on", "keep going"]
    case .ar: ["المزيد", "اقرأ المزيد", "اقرأ الباقي", "الباقي", "أكمل", "تابع", "واصل", "استمر"].map { words($0).joined(separator: " ") }
    }
    return commands.contains(words(heard).joined(separator: " "))
  }

  /// Ce qui désigne un choix par son rang, et ce qui l'entoure sans le changer.
  private struct Vocabulary: Sendable {
    var numbers: [String: Int]
    var filler: Set<String>
    var last: Set<String>

    init(spellings: [[String]], filler: Set<String>, last: Set<String>) {
      numbers = Dictionary(uniqueKeysWithValues: spellings.enumerated().flatMap { index, list in list.map { ($0, index + 1) } })
      (self.filler, self.last) = (filler, last)
    }
  }

  private static var vocabulary: Vocabulary {
    switch Tongue.current {
    case .fr: french
    case .en: english
    case .ar: arabic
    }
  }

  /// « non » et « pas » ne sont pas du remplissage.
  private static let french = Vocabulary(
    spellings: [
      ["1", "un", "une", "premier", "premiere"], ["2", "deux", "deuxieme", "second", "seconde"], ["3", "trois", "troisieme"], // fr : à l'oral
      ["4", "quatre", "quatrieme"], ["5", "cinq", "cinquieme"], ["6", "six", "sixieme"], ["7", "sept", "septieme"],
      ["8", "huit", "huitieme"], ["9", "neuf", "neuvieme"],
    ],
    filler: [
      "la", "le", "l", "les", "de", "numero", "reponse", "option", "choix", "je", "prends", "choisis", "veux", "c", "est", "ce", "sera", "plutot", "oui", "merci", // fr : à l'oral
    ],
    last: ["dernier", "derniere"])

  /// Ni « no », ni « not », ni « that ». « to », « too » et « for » sonnent comme des nombres : ils ne comptent pas.
  private static let english = Vocabulary(
    spellings: [
      ["1", "one", "first"], ["2", "two", "second"], ["3", "three", "third"], ["4", "four", "fourth"], ["5", "five", "fifth"],
      ["6", "six", "sixth"], ["7", "seven", "seventh"], ["8", "eight", "eighth"], ["9", "nine", "ninth"],
    ],
    filler: ["the", "number", "answer", "option", "choice", "i", "ll", "take", "pick", "choose", "want", "it", "s", "is", "please", "yes", "thanks"],
    last: ["last"])

  /// Écrit comme `words` le rend : sans hamza, « ه » pour « ة », « ي » pour « ى ». « لا » et « ليس » ne sont pas du remplissage,
  /// et « الاثنين » est aussi le lundi : il ne compte pas.
  private static let arabic = Vocabulary(
    spellings: [
      ["1", "واحد", "واحده", "اول", "الاول", "الاولي"], ["2", "اثنان", "اثنين", "اثنتان", "اثنتين", "ثاني", "الثاني", "الثانيه"],
      ["3", "ثلاثه", "ثلاث", "الثالث", "الثالثه"], ["4", "اربعه", "اربع", "الرابع", "الرابعه"], ["5", "خمسه", "خمس", "الخامس", "الخامسه"],
      ["6", "سته", "ست", "السادس", "السادسه"], ["7", "سبعه", "سبع", "السابع", "السابعه"], ["8", "ثمانيه", "ثمان", "ثماني", "الثامن", "الثامنه"],
      ["9", "تسعه", "تسع", "التاسع", "التاسعه"],
    ],
    filler: [
      "رقم", "الرقم", "خيار", "الخيار", "اجابه", "الاجابه", "الجواب", "انا", "اختار", "ساختار", "اريد", "اخذ", "ساخذ", "هو", "هي", "من", "فضلك", "لو", "سمحت", "نعم", "شكرا",
    ],
    last: ["الاخير", "الاخيره"])

  /// En anglais, « one » désigne aussi « celui » : « the first one » est le premier, « the one » et « that one »
  /// ne désignent rien. `nil` : le mot est ambigu.
  private static func ranked(_ heard: [String]) -> [String]? {
    var said = heard.filter { !vocabulary.filler.contains($0) }
    guard Tongue.current == .en, heard.count > 1, heard.last == "one" else { return said }
    let before = heard[heard.count - 2]
    if vocabulary.last.contains(before) || (before != "one" && vocabulary.numbers[before] != nil && Int(before) == nil) {
      said.removeLast()
    } else if !["number", "option", "choice", "answer"].contains(before) {
      return nil
    }
    return said
  }

  private enum Choice {
    case option(String)
    /// Un numéro qui ne désigne rien : redemander.
    case nothing
    case other
  }

  private static func choice(_ heard: [String], _ options: [QuestionOption]) -> Choice {
    guard !heard.isEmpty else { return .other }
    let bare = { (list: [String]) in list.filter { !vocabulary.filler.contains($0) }.joined() }
    let said = heard.filter { !vocabulary.filler.contains($0) }
    if let exact = options.first(where: { words($0.label) == heard }) ?? options.first(where: { !said.isEmpty && bare(words($0.label)) == said.joined() }) {
      return .option(exact.label)
    }
    if !options.isEmpty, let said = ranked(heard), said.count == 1 {
      if let number = vocabulary.numbers[said[0]] { return options.indices.contains(number - 1) ? .option(options[number - 1].label) : .nothing }
      if vocabulary.last.contains(said[0]) { return .option(options[options.count - 1].label) }
    }
    return .other
  }

  /// La réponse entendue à une question : un numéro, le texte d'un choix, sinon une réponse libre.
  /// `nil` : rien de compris, à redemander.
  public static func answer(_ heard: String, to question: ChatQuestion) -> [String]? {
    let said = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    switch choice(words(said), question.options) {
    case .option(let label): return [label]
    case .nothing: return nil
    case .other: break
    }
    if question.multiple {
      let joints = switch Tongue.current {
      case .fr: /,|;|\bet\b|\bpuis\b/
      case .en: /,|;|\b[Aa]nd\b|\b[Tt]hen\b/
      // « و » se colle au mot qui suit.
      case .ar: /,|;|،|؛|\sثم\s|\sو/
      }
      let parts = said.split(separator: joints).map { words(String($0)) }.filter { !$0.isEmpty }
      let labels = parts.compactMap { part -> String? in if case .option(let label) = choice(part, question.options) { label } else { nil } }
      if !parts.isEmpty, labels.count == parts.count { return labels }
    }
    return !words(said).isEmpty && (question.freeText || question.options.isEmpty) ? [said] : nil
  }

  // MARK: Siri

  /// La session dont on parle quand rien n'est précisé : la dernière à avoir bougé.
  public static func latest(_ sessions: [Session], waitingFirst: Bool = false) -> Session? {
    let talking = sessions.filter { $0.kind.talks && $0.state == .running }
    let waiting = waitingFirst ? talking.filter(\.waiting) : []
    return (waiting.isEmpty ? talking : waiting).max { ($0.lastActivityMs ?? $0.createdAtMs) < ($1.lastActivityMs ?? $1.createdAtMs) }
  }

  /// Ce que Siri dit d'une session. Une demande s'annonce, et ne se règle jamais d'ici.
  public static func news(_ chat: Chat, name: String, tool: String) -> String {
    if let request = chat.requests.first {
      if case .questions(let body) = request.content, let first = body.questions.first {
        if first.secret { return tr("\(name) vous pose une question. Ouvrez Merja pour répondre.") }
        return tr("\(name) vous pose une question. \(sentences(first.question).joined(separator: " ")) Ouvrez Merja pour répondre.")
      }
      return tr("\(name) vous attend. \(permission(request.content, tool: tool))")
    }
    if chat.busy { return tr("\(name) travaille encore.") }
    guard let reply = chat.reply(after: chat.lastUserOrder) else { return tr("\(name) n’a pas encore répondu.") }
    let speech = summary(reply)
    return speech.rest.isEmpty ? "\(name). \(speech.text)" : tr("\(name). \(speech.text) La suite est dans Merja.")
  }
}

extension Chat {
  /// Le dernier message de l'agent après ce rang.
  public func reply(after order: Int) -> String? {
    items.reversed().lazy.compactMap { item -> String? in
      guard item.order > order, case .assistant(let body) = item.content, !body.text.isEmpty else { return nil }
      return body.text
    }.first
  }
}
