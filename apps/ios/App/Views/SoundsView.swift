import MerjaKit
import SwiftUI

/// Ce que l'app fait entendre, et ce que sonnent ses notifications.
struct SoundsView: View {
  @State private var sounds = SoundSettings.current
  @State private var volume = Double(SoundSettings.current.volume)
  @State private var isSliding = false

  var body: some View {
    List {
      Section {
        Toggle(tr("Jouer des sons"), isOn: Binding { sounds.on } set: { on in change { $0.on = on } }).tint(Ink.action)
        VStack(alignment: .leading, spacing: 2) {
          LabeledContent(tr("Volume"), value: Format.percent(volume)).monospacedDigit()
          Slider(value: $volume, in: 0...100, step: 5) { Text(tr("Volume")) } onEditingChanged: { sliding in
            isSliding = sliding
            if !sliding { settle() }
          }
          .frame(minHeight: 44)
          .accessibilityValue(Format.percent(volume))
        }
        // VoiceOver change la valeur sans tenir le curseur.
        .onChange(of: volume) { if !isSliding { settle() } }
      } footer: { Note(tr("Un seul son à la fois, une question d’abord. Rien pour un sous-agent. App fermée, le volume est celui de la sonnerie de l’iPhone, et le mode silencieux coupe tout.")) }
        .listRowBackground(Ink.card)

      Section {
        ForEach(SoundStyle.allCases, id: \.self) { style in
          Button {
            Haptics.tick()
            change(hear: (style, .asks)) { $0.style = style }
          } label: {
            HStack {
              Text(style.label).foregroundStyle(.primary)
              Spacer()
              Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Ink.accent).opacity(style == sounds.style ? 1 : 0).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(style == sounds.style ? .isSelected : [])
          .accessibilityIdentifier("sounds.style.\(style.rawValue)")
        }
      } header: { SectionTitle(tr("Style des sons")) }
        .listRowBackground(Ink.card)

      Section {
        ForEach(SoundMoment.listed, id: \.self) { row($0) }
      } header: { SectionTitle(tr("Chaque moment")) }
        .listRowBackground(Ink.card)
    }
    .page().navigationTitle(tr("Sons")).toolbarTitleDisplayMode(.inline)
    // L'écran des réglages prépare celui-ci d'avance : au retour, il rendrait les choix d'avant, et le suivant les écraserait.
    .onAppear {
      sounds = .current
      volume = Double(sounds.volume)
    }
  }

  private func row(_ moment: SoundMoment) -> some View {
    let general = tr("Style général (\(sounds.style.label))")
    let chosen = switch sounds.moments[moment] {
    case .silent?: tr("Aucun son")
    case .style(let style)?: style.label
    case nil: general
    }
    let heard = sounds.style(for: moment)
    return VStack(alignment: .leading, spacing: 0) {
      Text(moment.label).accessibilityHidden(true)
      HStack(spacing: 8) {
        Menu {
          Picker(moment.label, selection: Binding { sounds.moments[moment] } set: { pick($0, for: moment) }) {
            Text(general).tag(SoundPick?.none)
            ForEach(SoundStyle.allCases, id: \.self) { Text($0.label).tag(SoundPick?.some(.style($0))) }
            Text(tr("Aucun son")).tag(SoundPick?.some(.silent))
          }
        } label: {
          HStack(spacing: 4) {
            Text(chosen).multilineTextAlignment(.leading)
            Image(systemName: "chevron.up.chevron.down").font(.caption).accessibilityHidden(true)
          }
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          .contentShape(.rect)
        }
        .accessibilityLabel(tr("Son : \(moment.label)"))
        .accessibilityValue(chosen)
        .accessibilityIdentifier("sounds.pick.\(moment.rawValue)")
        Button {
          if let heard { Chime.shared.sample(heard, moment) }
        } label: {
          Image(systemName: "speaker.wave.2").frame(width: 44, height: 44).contentShape(.rect)
        }
        .disabled(heard == nil)
        .accessibilityLabel(tr("Écouter : \(moment.label)"))
        .accessibilityIdentifier("sounds.hear.\(moment.rawValue)")
      }
      // Sans ce style, toucher la ligne déclencherait les deux commandes.
      .buttonStyle(.borderless)
    }
    .padding(.top, 8)
  }

  private func pick(_ choice: SoundPick?, for moment: SoundMoment) {
    var next = sounds
    next.moments[moment] = choice
    change(hear: next.style(for: moment).map { ($0, moment) }) { $0 = next }
  }

  /// Le volume s'enregistre, et s'entend, quand le curseur est relâché.
  private func settle() {
    let chosen = Int(volume.rounded())
    guard chosen != sounds.volume else { return }
    change(hear: (sounds.style, .done)) { $0.volume = chosen }
  }

  private func change(hear: (SoundStyle, SoundMoment)? = nil, _ edit: (inout SoundSettings) -> Void) {
    var next = sounds
    edit(&next)
    // Les serveurs n'apprennent que ce qui change leurs notifications.
    let isNews = next.push != sounds.push
    next.save()
    sounds = next
    if isNews { Task { await IslandKeeper.shared.register() } }
    if let hear { Chime.shared.sample(hear.0, hear.1) }
  }
}
