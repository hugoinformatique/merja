import MerjaKit
import SwiftUI

extension RoutineRun {
  var tint: Color {
    switch outcome {
    case .failed: Ink.danger
    case .waiting, .skipped, .limited: Ink.warn
    default: Ink.soft
    }
  }
}

extension Routine {
  /// « tous les jours à 09:00 », puis le prochain passage.
  var summary: [String] {
    let rhythmText = Planning.text(rhythm)
    let when = timezone == TimeZone.current.identifier ? rhythmText : tr("\(rhythmText) (fuseau \(timezone))")
    let next = !enabled ? tr("arrêtée") : nextAtMs.map { tr("prochain passage \(Planning.moment(ms: $0))") } ?? tr("aucun passage à venir")
    return [when, next]
  }

  /// Le nom du projet, sinon le dossier.
  func place(_ projects: [Project]?) -> String {
    let path = projectPath ?? cwd
    if path == "~" { return tr("Dossier personnel") }
    return projects?.first { $0.path == path }?.name ?? Format.name(of: path)
  }
}

/// Tâches que le serveur lance seul, à l'heure dite.
struct RoutinesView: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @State private var isAdding = false

  var body: some View {
    List {
      Loaded(value: store.routines, failure: store.failures[.routines], retry: { await store.read(.routines) }) { routines in
        if routines.isEmpty {
          Quiet(title: tr("Aucune tâche programmée"), message: tr("Confiez à un agent une demande qui revient : le serveur la lance à l’heure dite, même iPhone éteint.")).bare()
          Button(tr("Programmer une tâche")) { isAdding = true }.prominent().controlSize(.large).frame(maxWidth: .infinity).bare()
        }
        ForEach(routines) { routine in
          NavigationLink(value: Route.routine(routine.id)) { row(routine) }
            .rowCard()
            .swipeActions(edge: .leading) {
              Button(routine.enabled ? tr("Arrêter") : tr("Reprendre"), systemImage: routine.enabled ? "pause" : "play") { Task { await model.toggle(routine, in: store) } }.tint(Ink.action)
            }
        }
      }
    }
    .listStyle(.insetGrouped).page()
    .navigationTitle(tr("Tâches programmées")).toolbarTitleDisplayMode(.inline)
    .toolbarVisibility(.hidden, for: .tabBar)
    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tr("Programmer une tâche"), systemImage: "plus") { isAdding = true }.disabled(store.link != .online) } } // fr : « plus » est un nom de symbole
    .refreshable { await store.read(.routines) }
    // Les dates vieillissent : « demain » devient « aujourd'hui ».
    .task {
      while !Task.isCancelled {
        await store.read(.routines)
        try? await Task.sleep(for: .seconds(60))
      }
    }
    .sheet(isPresented: $isAdding) { RoutineForm().environment(store).environment(model).tint(Ink.accent) }
  }

  private func row(_ routine: Routine) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(routine.name).font(.body.weight(.semibold)).foregroundStyle(routine.enabled ? Color.primary : Ink.soft)
      Text(Format.opening((routine.summary + [store.worktrees.name(at: routine.cwd) ?? routine.place(store.projects)]).joined(separator: ", "))).font(.subheadline).foregroundStyle(Ink.soft)
      if let run = routine.runs.first { Text("\(Planning.outcome(run)), \(Planning.moment(ms: run.atMs))").font(.subheadline).foregroundStyle(run.tint) }
    }
    .padding(.vertical, 3)
    .accessibilityElement(children: .combine)
  }
}

/// Une tâche : son réglage, ses derniers passages et ce qu'on peut en faire.
struct RoutineView: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  var id: String
  @State private var isEditing = false
  @State private var isRemoving = false
  @State private var isRunning = false

  private var routine: Routine? { store.routines?.first { $0.id == id } }

  var body: some View {
    List {
      Loaded(value: store.routines, failure: store.failures[.routines], retry: { await store.read(.routines) }) { _ in
        if let routine { content(routine) } else { Quiet(title: tr("Cette tâche n’existe plus"), message: tr("Elle a été supprimée, peut-être depuis un autre appareil.")).bare() }
      }
    }
    .listStyle(.insetGrouped).page()
    .navigationTitle(routine?.name ?? tr("Tâche")).toolbarTitleDisplayMode(.inline)
    .toolbarVisibility(.hidden, for: .tabBar)
    .toolbar { if routine != nil { ToolbarItem(placement: .topBarTrailing) { Button(tr("Modifier")) { isEditing = true } } } }
    .refreshable { await store.read(.routines) }
    .task {
      await store.read(.routines)
      if store.projects == nil { await store.read(.projects) }
    }
    .sheet(isPresented: $isEditing) { if let routine { RoutineForm(routine: routine).environment(store).environment(model).tint(Ink.accent) } }
    .confirmationDialog(tr("Supprimer « \(routine?.name ?? "") » ?"), isPresented: $isRemoving, titleVisibility: .visible) {
      Button(tr("Supprimer"), role: .destructive) {
        Task {
          if await model.attempt({ try await store.api.remove(routine: id) }) != nil {
            await store.read(.routines)
            dismiss()
          }
        }
      }
    } message: { Text(tr("La tâche et la liste de ses passages disparaissent. Les sessions qu’elle a ouvertes et sa copie de travail restent sur le serveur.")) }
  }

  @ViewBuilder private func content(_ routine: Routine) -> some View {
    Section {
      VStack(alignment: .leading, spacing: 6) {
        Text(Format.opening((routine.summary + [store.worktrees.name(at: routine.cwd) ?? routine.place(store.projects), routine.kind.toolName] + (routine.copy ? [tr("dans une copie")] : [])).joined(separator: ", ")))
          .font(.subheadline).foregroundStyle(Ink.soft)
      }
      .bare(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
    }
    // À part : dans la carte, l'ombre du bouton serait coupée.
    Section {
      Button {
        Task {
          isRunning = true
          if await model.attempt({ try await store.api.run(routine: id) }) != nil { Haptics.drop() }
          await store.read(.routines)
          await store.read(.sessions)
          isRunning = false
        }
      } label: { if isRunning { ProgressView().frame(maxWidth: .infinity) } else { Text(tr("Lancer maintenant")).fontWeight(.semibold).frame(maxWidth: .infinity) } }
        .listButton().disabled(isRunning || store.link != .online).bare()
    }
    Section {
      Toggle(tr("Activée"), isOn: Binding { routine.enabled } set: { _ in Task { await model.toggle(routine, in: store) } })
        .tint(Ink.action).rowCard()
    }
    Section { Text(routine.text).textSelection(.enabled).rowCard() } header: { SectionTitle(tr("La demande")) }
    Section {
      if routine.runs.isEmpty { Text(tr("Aucun passage pour l’instant")).foregroundStyle(Ink.soft).rowCard() }
      ForEach(routine.runs) { run in
        VStack(alignment: .leading, spacing: 4) {
          Text(Format.opening(Planning.moment(ms: run.atMs))).font(.body.weight(.semibold))
          Text(Planning.outcome(run)).font(.subheadline).foregroundStyle(run.tint)
          if let summary = run.summary { Text(summary).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(4) }
          // L'agent retire la session d'un passage quand elle n'existe plus.
          if let session = run.sessionId {
            Button(tr("Ouvrir la session")) { model.paths[model.tab, default: []].append(.session(session)) }.buttonStyle(.borderless).frame(minHeight: 44, alignment: .leading)
          }
        }
        .padding(.vertical, 3)
        .rowCard()
      }
    } header: { SectionTitle(tr("Derniers passages")) }
    Section {
      Button(tr("Supprimer la tâche"), role: .destructive) { isRemoving = true }.tint(.red).rowCard()
    }
  }
}

/// Le réglage d'une tâche, à lire comme une phrase : quoi, où, quand.
struct RoutineForm: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @Environment(\.dismiss) private var dismiss

  enum Pace: String, CaseIterable {
    case once = "Une fois" // fr : valeur interne, le libellé est dans label
    case weekly = "Certains jours" // fr : valeur interne, le libellé est dans label
    case monthly = "Chaque mois" // fr : valeur interne, le libellé est dans label

    var label: String {
      switch self {
      case .once: tr("Une fois")
      case .weekly: tr("Certains jours")
      case .monthly: tr("Chaque mois")
      }
    }
  }

  private var routine: Routine?
  @State private var name: String
  @State private var text: String
  @State private var tool: SessionKind
  @State private var account: String?
  @State private var cwd: String?
  @State private var copy: Bool
  @State private var pick: LaunchPick
  @State private var pace: Pace
  @State private var days: Set<Weekday>
  @State private var monthDay: Int
  /// Jour et heure ensemble : la date ne sert qu'à « Une fois ».
  @State private var when: Date
  @State private var isChecked = false
  @State private var isSaving = false
  @State private var failure: Failure?

  init(routine: Routine? = nil, name: String = "", text: String = "", cwd: String? = nil) {
    self.routine = routine
    _name = State(initialValue: routine?.name ?? name)
    _text = State(initialValue: routine?.text ?? text)
    _tool = State(initialValue: routine?.kind ?? .claude)
    _account = State(initialValue: routine?.accountId)
    _cwd = State(initialValue: routine?.cwd ?? cwd)
    _copy = State(initialValue: routine?.copy ?? false)
    _pick = State(initialValue: LaunchPick(model: routine?.model, touched: routine?.effort))
    var (pace, days, monthDay) = (Pace.weekly, Set(Planning.week), 1)
    let calendar = Calendar.current
    func at(_ time: String, on day: Date) -> Date {
      let parts = time.split(separator: ":").compactMap { Int($0) }
      return parts.count == 2 ? calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day) ?? day : day
    }
    var when = at("09:00", on: calendar.date(byAdding: .day, value: 1, to: .now) ?? .now)
    switch routine?.rhythm {
    case .once(let once)?: (pace, when) = (.once, Format.date(ms: once.atMs))
    case .weekly(let weekly)?: (days, when) = (Set(weekly.days), at(weekly.at, on: when))
    case .monthly(let monthly)?: (pace, monthDay, when) = (.monthly, monthly.day, at(monthly.at, on: when))
    default: break
    }
    _pace = State(initialValue: pace)
    _days = State(initialValue: days)
    _monthDay = State(initialValue: monthDay)
    _when = State(initialValue: when)
  }

  private var folder: String { cwd ?? store.projects?.first?.path ?? "~" }
  private var project: Project? { store.projects?.first { $0.path == folder } }
  private var copyable: Bool { project?.git?.head != nil || (routine?.copy == true && folder == routine?.cwd) }
  private var accounts: [Account] { (store.accounts?.accounts ?? []).filter { $0.tool.rawValue == tool.rawValue && $0.login != .loggedOut } }

  private var at: String {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: when)
    return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
  }

  private var rhythm: Rhythm? {
    switch pace {
    case .once: .once(.init(atMs: Format.ms(when) / 60_000 * 60_000))
    case .weekly: days.isEmpty ? nil : .weekly(.init(at: at, days: Planning.week.filter(days.contains)))
    case .monthly: .monthly(.init(at: at, day: monthDay))
    }
  }

  private var preview: String {
    guard let rhythm else { return tr("Choisissez au moins un jour") }
    if let next = Planning.next(rhythm) { return tr("Prochain passage \(Planning.moment(ms: next))") }
    return pace == .once ? tr("Cette heure est passée") : tr("Prochain passage indisponible")
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField(tr("Nom"), text: $name, prompt: .hint(tr("Nom"))).accessibilityLabel(tr("Nom"))
          TextField(tr("Demande"), text: $text, prompt: .hint(tr("Que faut-il demander ?")), axis: .vertical).lineLimit(3...10).accessibilityLabel(tr("La demande"))
        } footer: {
          if isChecked, trimmed(name).isEmpty { Text(tr("Donnez un nom à cette tâche")).foregroundStyle(Ink.danger) }
          else if isChecked, trimmed(text).isEmpty { Text(tr("Écrivez la demande à envoyer")).foregroundStyle(Ink.danger) }
        }
        .listRowBackground(Ink.card)
        Section {
          Picker(tr("Outil"), selection: $tool) {
            Text("Claude Code").tag(SessionKind.claude)
            Text("Codex").tag(SessionKind.codex)
          }
          if accounts.count > 1 {
            Picker(tr("Compte"), selection: $account) {
              Text(tr("Principal")).tag(String?.none)
              ForEach(accounts.filter { !$0.default }) { Text($0.label).tag(String?.some($0.id)) }
            }
          }
          Picker(tr("Dossier"), selection: Binding { folder } set: { cwd = $0 }) {
            ForEach(store.projects ?? []) { Text($0.name).tag($0.path) }
            if project == nil, folder != "~" { Text(store.worktrees.name(at: folder) ?? Format.name(of: folder)).tag(folder) }
            Text(tr("Dossier personnel")).tag("~")
          }
          .pickerStyle(.navigationLink)
          if copyable {
            Picker(tr("Travailler"), selection: $copy) {
              Text(tr("Dans le dossier")).tag(false)
              Text(tr("Dans une copie")).tag(true)
            }
          }
        } footer: { if copy, copyable { Note(tr("Toujours la même copie, avec sa branche. Vos fichiers ne sont pas touchés.")) } }
          .listRowBackground(Ink.card)
        EffortPicker(pick: $pick, tool: tool.toolName)
        Section {
          Picker(tr("Quand"), selection: $pace) { ForEach(Pace.allCases, id: \.self) { Text($0.label).tag($0) } }
            .pickerStyle(.segmented)
          if pace == .weekly { week }
          if pace == .once { DatePicker(tr("Date"), selection: $when, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date) }
          if pace == .monthly {
            Picker(tr("Jour du mois"), selection: $monthDay) { ForEach(1...31, id: \.self) { Text($0 == 1 ? tr("1er") : "\($0)").tag($0) } }
          }
          DatePicker(tr("Heure"), selection: $when, displayedComponents: .hourAndMinute)
        } footer: { Note(footer) }
          .listRowBackground(Ink.card)
        if let failure { Section { FailureView(failure: failure) }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
      }
      .environment(\.locale, Tongue.current.locale)
      .page()
      .scrollDismissesKeyboard(.immediately)
      .navigationTitle(routine == nil ? tr("Nouvelle tâche") : tr("La tâche")).toolbarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button(tr("Fermer"), systemImage: "xmark") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button { save() } label: { if isSaving { ProgressView() } else { Text(routine == nil ? tr("Programmer") : tr("Enregistrer")).foregroundStyle(.white) } }
            .prominent().disabled(isSaving || store.link != .online)
        }
      }
    }
    .interactiveDismissDisabled(isSaving)
    .task {
      async let projects: Void = store.read(.projects)
      async let accounts: Void = store.read(.accounts)
      _ = await (projects, accounts)
    }
    .readsLaunch(launch, into: $pick, store: store)
    .onChange(of: tool) {
      account = nil
      pick = LaunchPick()
    }
  }

  private var launch: LaunchRequest {
    pick.request(kind: tool, account: account, folder: folder == "~" ? nil : folder, text: text)
  }

  private var footer: String {
    var lines = [preview]
    if pace == .monthly, monthDay >= 29 { lines.append(tr("Un mois plus court passe son dernier jour.")) }
    if let routine, routine.timezone != TimeZone.current.identifier {
      lines.append(tr("Cette tâche suit le fuseau \(routine.timezone). En enregistrant, ses heures seront celles de cet appareil, \(TimeZone.current.identifier)."))
    }
    if routine == nil { lines.append(tr("Comme dans une session ordinaire, les autorisations de l’outil attendront votre réponse.")) }
    return lines.joined(separator: "\n\n")
  }

  /// Sept boutons en ligne ; en très grands caractères, une liste.
  private var week: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 2) { ForEach(Planning.week, id: \.self) { day($0, short: true) } }
      VStack(spacing: 4) { ForEach(Planning.week, id: \.self) { day($0, short: false) } }
    }
  }

  private func day(_ day: Weekday, short: Bool) -> some View {
    let name = Planning.dayNames[Planning.week.firstIndex(of: day) ?? 0]
    let isOn = days.contains(day)
    return Button {
      Haptics.tick()
      if isOn { days.remove(day) } else { days.insert(day) }
    } label: {
      Text(short ? String(name.prefix(3)) : name).font(.subheadline.weight(isOn ? .semibold : .regular))
        .lineLimit(1).fixedSize()
        .foregroundStyle(isOn ? Ink.card : Color.primary)
        .frame(minWidth: 43, maxWidth: .infinity, minHeight: 44)
        .background(isOn ? Ink.action : Ink.sunken, in: .capsule)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(name)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }

  private func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

  private func save() {
    isChecked = true
    guard !trimmed(name).isEmpty, !trimmed(text).isEmpty, let rhythm, Planning.next(rhythm) != nil else { return }
    let settings = RoutineSettings(
      accountId: account, copy: copy && copyable, cwd: folder, effort: pick.effort(for: launch), enabled: routine?.enabled ?? true, kind: tool, model: pick.model, name: trimmed(name),
      rhythm: rhythm, text: text, timezone: TimeZone.current.identifier)
    Task {
      (isSaving, failure) = (true, nil)
      defer { isSaving = false }
      do {
        if let routine { _ = try await store.api.update(routine: routine.id, settings) } else { _ = try await store.api.create(routine: settings) }
        await store.read(.routines)
        Haptics.drop()
        dismiss()
      } catch {
        Haptics.failure()
        let found = error as? Failure ?? .offline
        // Le code du terminal parle de « message » : ici, c'est la demande de la tâche.
        failure = found.code == "invalid_message" ? Failure("invalid_request_text", detail: found.detail) : found
      }
    }
  }
}
