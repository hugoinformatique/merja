import Foundation
import Testing

@testable import MerjaKit

private func english<T>(_ body: () throws -> T) rethrows -> T { try Tongue.$forced.withValue(.en, operation: body) }

/// L'heure anglaise suit la région de la machine de test : douze ou vingt-quatre heures.
private func hour(_ said: String) -> String {
  said.replacingOccurrences(of: "\u{202f}", with: " ").replacingOccurrences(of: "6:40 PM", with: "18:40").replacingOccurrences(of: "6:40 pm", with: "18:40")
}

@Suite struct EnglishTests {
  let zone = TimeZone(identifier: "Europe/Paris")!

  private func date(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    Format.calendar(zone).date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
  }

  @Test func datesAreSaidInEnglish() {
    english {
      let now = date(22, 15, 30)
      func ago(_ at: Date) -> String { Format.ago(ms: Format.ms(at), now: now, zone: zone) }
      func when(_ at: Date) -> String { hour(Format.when(ms: Format.ms(at), now: now, zone: zone)) }
      func moment(_ at: Date) -> String { hour(Format.moment(ms: Format.ms(at), now: now, zone: zone)) }
      #expect(ago(now) == "just now")
      #expect(ago(date(22, 15, 18)) == "12\u{a0}min" || ago(date(22, 15, 18)) == "12 min")
      #expect(ago(date(21, 23)) == "yesterday")
      #expect(ago(date(4)).contains("Dec"))
      #expect(when(date(22, 18, 40)) == "at 18:40")
      #expect(when(date(23, 18, 40)) == "tomorrow at 18:40")
      #expect(when(date(24, 18, 40)) == "Thursday at 18:40")
      #expect(when(date(21, 18, 40)) == "yesterday at 18:40")
      #expect(when(date(30, 18, 40)).hasSuffix(" at 18:40"))
      #expect(moment(date(22, 18, 40)) == "Today at 18:40")
      #expect(moment(date(21, 18, 40)) == "Yesterday at 18:40")
      #expect(DayReport.title("2026-12-26", now: now, zone: zone).hasPrefix("Saturday"))
    }
  }

  @Test func waitsAndRhythmsAreWholeSentences() {
    english {
      let now = date(22, 15, 30)
      let wait = Wait(createdAtMs: Format.ms(now), event: .port, id: "w", target: "3000", untilMs: Format.ms(date(22, 18, 40)))
      #expect(hour(wait.sentence(now: now, zone: zone)) == "Waiting for port 3000 to respond, until 18:40")
      #expect(Planning.text(.monthly(.init(at: "08:00", day: 1)), now: now, zone: zone).hasPrefix("on the 1st of the month at "))
      #expect(Planning.text(.weekly(.init(at: "08:00", days: [.monday, .thursday])), now: now, zone: zone).hasPrefix("Mondays and Thursdays at "))
    }
  }

  @Test func durationsNumbersAndLists() {
    english {
      #expect(Format.lasting(ms: 8_000) == "8 s")
      #expect(Format.lasting(ms: 72_000) == "1 min 12 s")
      #expect(Format.delay(ms: 245 * 60_000) == "4 h 05 min")
      #expect(Format.count(940) == "940")
      #expect(Format.count(1_200_000_000) == "1.2B")
      #expect(Format.count(388_000) == "388k")
      #expect(Format.percent(12) == "12%")
      #expect(Format.gigabytes(3_758_096_384) == "3.5 GB")
      #expect(Format.list(["Ann", "Bo"]) == "Ann and Bo")
      #expect(Format.list(["Ann", "Bo", "Cy"]) == "Ann, Bo, and Cy")
    }
    #expect(Format.count(1_200_000_000) == "1,2\u{a0}Md")
  }

  @Test func pluralsAndFailures() {
    english {
      #expect(Format.plural(1, "réussi", "réussis") == "1 passed")
      #expect(Format.plural(3, "élément", "éléments") == "3 items")
      #expect(Failure.offline.what == "The server isn’t responding")
      #expect(Failure("certificate_changed").what == "The server’s identity has changed")
      #expect(Failure("inconnu").what == "The server refused this action")
      #expect(PullStanding.approved.rawValue == "Ready to merge")
      #expect(Carryover.offer == "Carry on in a new session")
    }
    #expect(PullStanding.approved.rawValue == "Prête à fusionner")
  }

  @Test func aNotificationIsWrittenInEnglish() throws {
    let live = Live(
      ask: nil, atMs: 0, lines: [LiveLine(agents: 0, folder: "shop", kind: .claude, mood: .done, name: "Home", session: "s", sinceMs: 0, workedMs: 72_000)],
      more: 0, server: "shop", waiting: 0, working: 0)
    try english {
      let done = try #require(NoticeText(note: "done", about: "Home", live: live, guarded: false))
      #expect(done.body == "Done in 1 min 12 s")
      let limit = try #require(NoticeText(note: "limit", about: "Home", live: live, guarded: false))
      #expect(limit.body == "The account limit is reached. Switch accounts to continue.")
    }
  }

  @Test func englishVoiceCommandsAreAsCautiousAsFrench() {
    let question = ChatQuestion(
      freeText: false, id: "q", multiple: true, options: ["Morning", "Noon", "Evening"].map { QuestionOption(label: $0) }, question: "When?", secret: false)
    english {
      for said in ["Stop.", "stop Merja"] { #expect(Spoken.isStop(said)) }
      for said in ["don’t stop", "the bus stop", "arrête"] { #expect(!Spoken.isStop(said)) }
      for said in ["More", "read the rest"] { #expect(Spoken.isMore(said)) }
      for said in ["one more", "no more", "suite"] { #expect(!Spoken.isMore(said)) }
      for said in ["two", "the second one", "number two", "I’ll take the second", "option 2, please", "noon"] {
        #expect(Spoken.answer(said, to: question) == ["Noon"], "\(said)")
      }
      #expect(Spoken.answer("the last one", to: question) == ["Evening"])
      #expect(Spoken.answer("one", to: question) == ["Morning"])
      #expect(Spoken.answer("one and three", to: question) == ["Morning", "Evening"])
      // « one » qui veut dire « celui », homophones, refus et hésitations : rien n'est choisi.
      for said in ["that one", "the one", "one second", "to", "for", "not the first", "don’t take two", "wait", "four"] {
        #expect(Spoken.answer(said, to: question) == nil, "\(said)")
      }
    }
    // Les commandes anglaises ne valent rien en français.
    #expect(!Spoken.isMore("more"))
  }

  /// Une table anglaise complète : rien de vide, rien resté en français.
  @Test func theEnglishTableHoldsOnlyEnglish() {
    let table = Tongue.en.table
    let values = Array(table.phrases.values) + table.plurals.values.flatMap(\.values)
    #expect(values.count > 500)
    for value in values {
      #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      #expect(value.rangeOfCharacter(from: CharacterSet(charactersIn: "àâäçéèêëîïôöùûüœÀÂÇÉÈÊËÎÏÔÙÛŒ«»")) == nil, "\(value)")
    }
  }
}
