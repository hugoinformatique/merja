import PhotosUI
import MerjaKit
import SwiftUI
import UniformTypeIdentifiers

/// Images jointes au message en cours, au-dessus du champ.
struct PictureRow: View {
  var pictures: [Picture]
  var remove: (Picture.ID) -> Void

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        ForEach(Array(pictures.enumerated()), id: \.element.id) { index, picture in
          Image(uiImage: picture.thumb).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 14))
            .opacity(picture.saved == nil ? 0.5 : 1)
            .overlay { if picture.saved == nil { ProgressView() } }
            .accessibilityLabel(picture.saved == nil ? tr("Image \(index + 1), envoi en cours") : tr("Image \(index + 1)"))
            .overlay(alignment: .topTrailing) {
              Button { remove(picture.id) } label: {
                Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(.white)
                  .frame(width: 22, height: 22).background(.black.opacity(0.6), in: .circle)
                  .padding(4).frame(width: 44, height: 44, alignment: .topTrailing).contentShape(.rect)
              }
              .buttonStyle(.plain).accessibilityLabel(tr("Retirer l’image \(index + 1)"))
            }
            .transition(.scale(scale: 0.8).combined(with: .opacity))
        }
      }
      .padding(.horizontal, 10)
    }
    .scrollIndicators(.hidden)
    .padding(.top, 10)
  }
}

/// Fichiers joints au message en cours, au-dessus du champ.
struct FileRow: View {
  var files: [Joined]
  var remove: (Joined.ID) -> Void

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        ForEach(files) { file in
          HStack(spacing: 6) {
            if file.saved == nil { ProgressView() } else { Image(systemName: "doc").foregroundStyle(Ink.soft).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 0) {
              Text(file.name).font(.footnote).lineLimit(1).truncationMode(.middle).frame(maxWidth: 160, alignment: .leading)
              if let reading = file.reading { Text(reading).font(.caption2).foregroundStyle(Ink.soft).lineLimit(1) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(file.spoken)
            Button { remove(file.id) } label: {
              Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(Ink.soft).frame(width: 32, height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel(tr("Retirer \(file.name)"))
          }
          .padding(.leading, 12)
          .background(Ink.sunken, in: .capsule)
          .transition(.scale(scale: 0.8).combined(with: .opacity))
        }
      }
      .padding(.horizontal, 10)
    }
    .scrollIndicators(.hidden)
    .padding(.top, 10)
  }
}

/// Joindre une image ou un fichier : la photothèque, l'appareil photo, ce qui vient d'être copié, ou Fichiers.
struct PictureMenu: View {
  @Environment(AppModel.self) private var model
  @Environment(ServerStore.self) private var store
  @Environment(\.scenePhase) private var phase
  var conversation: Conversation
  /// Absent : le serveur ne garde pas de demandes.
  var prompts: (() -> Void)?
  @State private var isChoosing = false
  @State private var isShooting = false
  @State private var isBrowsing = false
  @State private var hasCopied = false
  @State private var chosen: [PhotosPickerItem] = []

  private var room: Int { Picture.most - conversation.pictures.count }

  var body: some View {
    Menu {
      if let prompts { Button(tr("Demandes enregistrées"), systemImage: "bookmark") { prompts() } }
      Group {
        Button(tr("Choisir des photos"), systemImage: "photo.on.rectangle") { isChoosing = true }
        if UIImagePickerController.isSourceTypeAvailable(.camera) { Button(tr("Prendre une photo"), systemImage: "camera") { isShooting = true } }
        if hasCopied { Button(tr("Coller l’image"), systemImage: "doc.on.clipboard") { paste() } }
      }
      .disabled(room <= 0)
      // Un agent plus ancien ne garde que les images.
      if store.can("sessions.files") { Button(tr("Choisir des fichiers"), systemImage: "doc") { isBrowsing = true } }
    } label: {
      Image(systemName: "plus").font(.body.weight(.semibold)).frame(width: 50, height: 50).contentShape(.circle) // fr : « plus » est un nom de symbole
    }
    .buttonStyle(.plain)
    .accessibilityLabel(tr("Ajouter"))
    .photosPicker(isPresented: $isChoosing, selection: $chosen, maxSelectionCount: max(1, room), selectionBehavior: .ordered, matching: .images)
    .onChange(of: chosen) { _, items in
      guard !items.isEmpty else { return }
      chosen = []
      // L'une après l'autre : elles gardent l'ordre choisi.
      Task { for item in items { await attach { try await item.loadTransferable(type: Data.self) } } }
    }
    .fileImporter(isPresented: $isBrowsing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
      guard case .success(let urls) = result else { return }
      Task { await take(urls) }
    }
    .fullScreenCover(isPresented: $isShooting) {
      Camera { photo in Task { await attach { try await PictureFile.data(of: photo) } } }.ignoresSafeArea()
    }
    .onChange(of: phase, initial: true) { hasCopied = UIPasteboard.general.hasImages }
    .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in hasCopied = UIPasteboard.general.hasImages }
  }

  /// Une image garde son chemin, le reste part comme fichier.
  private func take(_ urls: [URL]) async {
    for url in urls where Attached.isImage(url.lastPathComponent) { await attach { try await PickedFile.data(at: url) } }
    await conversation.join(urls.filter { !Attached.isImage($0.lastPathComponent) })
  }

  private func paste() {
    guard let image = UIPasteboard.general.image else { return }
    Task { await attach { image.pngData() } }
  }

  private func attach(_ load: () async throws -> Data?) async {
    await model.attempt {
      guard let data = try await load() else { throw Failure("invalid_image") }
      try await conversation.attach(data)
    }
  }
}

private struct Camera: UIViewControllerRepresentable {
  @Environment(\.dismiss) private var dismiss
  var taken: (UIImage) -> Void

  func makeUIViewController(context: Context) -> UIImagePickerController {
    let camera = UIImagePickerController()
    camera.sourceType = .camera
    camera.delegate = context.coordinator
    return camera
  }
  func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}
  func makeCoordinator() -> Coordinator { Coordinator(self) }

  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let camera: Camera
    init(_ camera: Camera) { self.camera = camera }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
      if let photo = info[.originalImage] as? UIImage { camera.taken(photo) }
      camera.dismiss()
    }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { camera.dismiss() }
  }
}
