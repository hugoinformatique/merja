import MerjaKit
import SwiftUI

/// L'état d'une session dans la marque de Merja. Aux bleus du logo : au travail. Ambre : elle vous attend.
struct DropMark: View {
  var mood: LiveMood
  var count = 1
  var size: CGFloat = 20

  var body: some View {
    ZStack {
      switch mood {
      case .asking:
        DropShape().fill(Ink.warn.gradient)
        sign("?", Ink.card, 0.46)
      case .working:
        LogoInk().clipShape(DropShape())
        // Le bleu du logo est le même en clair et en sombre : le nombre aussi.
        if count > 1 { sign("\(count)", Color(red: 0.043, green: 0.12, blue: 0.227), count > 9 ? 0.34 : 0.42).contentTransition(.numericText()) }
      case .limited:
        DropShape().stroke(Ink.danger, style: StrokeStyle(lineWidth: size * 0.08)).padding(size * 0.03)
        Capsule().fill(Ink.danger).frame(width: size * 0.28, height: size * 0.08).offset(heart)
      case .done:
        DropShape().fill(Ink.ok.opacity(0.2))
        Image(systemName: "checkmark").font(.system(size: size * 0.32, weight: .bold)).foregroundStyle(Ink.ok).offset(heart)
      case .unknown:
        DropShape().fill(.quaternary)
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }

  private var heart: CGSize { CGSize(width: DropShape.heart.width * size, height: DropShape.heart.height * size) }

  private func sign(_ text: String, _ color: Color, _ part: CGFloat) -> some View {
    Text(text).font(.system(size: size * part, weight: .heavy, design: .rounded)).foregroundStyle(color).offset(heart)
  }
}

nonisolated extension LiveMood {
  var words: String {
    switch self {
    case .asking: tr("vous attend")
    case .working: tr("au travail")
    case .limited: tr("limite atteinte")
    case .done: tr("a terminé")
    case .unknown: tr("état inconnu")
    }
  }

  var tint: Color {
    switch self {
    case .asking: Ink.warn
    case .working: Ink.water
    case .limited: Ink.danger
    case .done: Ink.ok
    case .unknown: .secondary
    }
  }
}
