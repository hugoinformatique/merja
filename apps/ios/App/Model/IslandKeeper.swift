import MerjaKit
import SwiftUI
import UIKit

/// Tient l'activité en direct à jour : par l'app quand elle est ouverte, par le serveur le reste du temps.
/// C'est ici que le serveur apprend où joindre l'île de cet iPhone.
final class IslandKeeper {
  static let shared = IslandKeeper()

  private var last: [String: Live] = [:]
  private var ending: [String: Task<Void, Never>] = [:]
  private var watched: Set<String> = []
  private var alertToken: String?
  private var startToken: String?
  private var turn: Task<Void, Never>?

  /// À l'ouverture : suit les activités que le serveur a pu lancer pendant que l'app était fermée.
  func start() {
    Task {
      await Island.startTokens { token in
        self.startToken = token.hex
        await self.register()
      }
    }
    Task { await Island.newcomers { self.watch($0) } }
    Task { for activity in await Island.all() { watch(activity) } }
  }

  func received(alertToken token: Data) {
    alertToken = token.hex
    Task { await register() }
  }

  // MARK: Affichage

  func show(_ live: Live, _ server: Server) async { await inTurn { await self.place(live, server) } }

  func hideAll() async { await inTurn { await Island.endAll() } }

  /// iOS répond quand il peut : sans file, deux états arrivés de près lanceraient deux îles.
  private func inTurn(_ work: @escaping () async -> Void) async {
    let before = turn
    let mine = Task {
      await before?.value
      await work()
    }
    turn = mine
    await mine.value
  }

  private func place(_ live: Live, _ server: Server) async {
    let link = server.id
    defer { last[link] = live }
    guard Choice.isOn(Choice.island), await Island.isAllowed() else { return }
    let isShown = await Island.isShown(link)
    if live.isQuiet {
      guard isShown, ending[link] == nil else { return }
      await Island.update(live, link)
      // Le résultat reste lisible un moment, puis l'île se libère.
      ending[link] = Task {
        try? await Task.sleep(for: .seconds(90))
        guard !Task.isCancelled else { return }
        await inTurn {
          // Un agent a pu reprendre pendant que la fin attendait son tour.
          guard let quiet = self.last[link], quiet.isQuiet else { return }
          await Island.end(link, live: quiet, after: 4 * 60)
          self.ending[link] = nil
        }
      }
      return
    }
    ending[link]?.cancel()
    ending[link] = nil
    if isShown {
      if last[link].map({ $0.isSame(as: live) }) != true { await Island.update(live, link) }
    } else if UIApplication.shared.applicationState == .active {
      // iOS ne laisse lancer une activité que depuis une app ouverte, ou par un envoi du serveur.
      await Island.begin(live, link, pushes: !server.isDemo && !Phone.isSimulator && Phone.pushEnvironment != nil)
    }
  }

  // MARK: Inscription auprès du serveur

  private func watch(_ activity: Island.Shown) {
    let link = activity.link
    guard link != Server.demo.id, watched.insert(activity.id).inserted else { return }
    let started = Format.ms(.now)
    Task {
      await Island.tokens(of: activity) { token in
        try? await Access.api(link)?.showing(PushActivity(startedAtMs: started, token: token.hex))
      }
    }
    Task {
      // Une autre activité a pu prendre la suite : ne pas l'effacer.
      guard await Island.hasEnded(activity), await !Island.isShown(link) else { return }
      try? await Access.api(link)?.showing(PushActivity(startedAtMs: started))
    }
  }

  /// Dit à chaque serveur comment joindre cet iPhone, et pour quoi.
  func register() async {
    guard alertToken != nil || startToken != nil, let environment = Phone.pushEnvironment, let bundle = Bundle.main.bundleIdentifier else { return }
    let isAllowed = await Island.isAllowed()
    let preferences = PushPreferences(
      activity: Choice.isOn(Choice.island) && isAllowed, asks: Choice.isOn(Choice.asks), done: Choice.isOn(Choice.done), limits: Choice.isOn(Choice.limits))
    for server in Vault.servers {
      guard let secrets = Vault.secrets(server.id), let api = Access.api(server) else { continue }
      try? await api.register(PushDevice(
        alertToken: alertToken, bundle: bundle, environment: environment, preferences: preferences, sealKey: secrets.sealKey, startToken: startToken))
    }
    if let store = AppModel.shared.store { await store.read(.push) }
  }
}

nonisolated extension Data {
  var hex: String { map { String(format: "%02x", $0) }.joined() }
}

nonisolated extension Live {
  /// Rien de visible n'a changé : inutile de réveiller l'île.
  func isSame(as other: Live) -> Bool {
    var (one, two) = (self, other)
    (one.atMs, two.atMs) = (0, 0)
    return one == two
  }
}

/// Cet iPhone.
enum Phone {
  nonisolated static var isSimulator: Bool {
    #if targetEnvironment(simulator)
    true
    #else
    false
    #endif
  }

  /// Le service d'Apple qui correspond à la signature de cette copie. `nil` : signée sans droit aux envois.
  static let pushEnvironment = PushEnvironment.allowed(
    byProfile: Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) })
}
