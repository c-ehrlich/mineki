import AVFoundation
import PhotosUI
import SwiftUI

struct ContextPhoto: View {
  @Binding var data: Data?
  @Binding var busy: Bool
  @Binding var error: String?
  @State private var item: PhotosPickerItem?
  @State private var library = false
  @State private var camera = false
  @State private var preview = false

  var body: some View {
    Group {
      if let data, let image = UIImage(data: data) {
        Button {
          preview = true
        } label: {
          Color.clear.frame(height: 150)
            .overlay { Image(uiImage: image).resizable().scaledToFill() }
            .clipped()
        }
        .accessibilityLabel("View context photo")
        .overlay(alignment: .bottomTrailing) {
          Menu {
            Button("Take Photo", systemImage: "camera", action: takePhoto)
            Button("Photo Library", systemImage: "photo") { library = true }
            Button("Remove Photo", systemImage: "trash", role: .destructive) { self.data = nil }
          } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44)
              .background(.regularMaterial, in: Circle())
          }
          .accessibilityLabel("Photo options")
          .padding(10)
        }
        .sheet(isPresented: $preview) {
          NavigationStack {
            Image(uiImage: image).resizable().scaledToFit()
              .navigationTitle("Context Photo").navigationBarTitleDisplayMode(.inline)
              .toolbar { Button("Done") { preview = false } }
          }
        }
      } else {
        HStack(spacing: 0) {
          photoButton("Take Photo", symbol: "camera", action: takePhoto)
          Divider().frame(height: 56)
          photoButton("Photo Library", symbol: "photo.on.rectangle") { library = true }
        }
        .padding(.vertical, 16)
      }
    }
    .buttonStyle(.borderless)
    .listRowInsets(EdgeInsets())
    .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: Circle()) } }
    .photosPicker(isPresented: $library, selection: $item, matching: .images)
    .onChange(of: item) {
      guard let item else { return }
      busy = true
      Task {
        defer {
          busy = false
          self.item = nil
        }
        do {
          guard let bytes = try await item.loadTransferable(type: Data.self),
            let jpeg = await Self.thumbnail(bytes)
          else { throw CocoaError(.fileReadCorruptFile) }
          data = jpeg
        } catch {
          self.error = "Couldn't load this photo. \(error.localizedDescription)"
        }
      }
    }
    .fullScreenCover(isPresented: $camera) {
      CameraPicker { image in
        camera = false
        guard let image else { return }
        busy = true
        Task {
          defer { busy = false }
          if let jpeg = await Self.thumbnail(image) {
            data = jpeg
          } else {
            error = "Couldn't save the photo. Try again."
          }
        }
      }
      .ignoresSafeArea()
    }
  }

  private func photoButton(_ title: String, symbol: String, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      VStack(spacing: 9) {
        Image(systemName: symbol).font(.largeTitle)
        Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
      }
      .frame(maxWidth: .infinity, minHeight: 100)
      .contentShape(Rectangle())
    }
  }

  private func takePhoto() {
    guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
      error = "This device has no available camera. Choose a photo from Photo Library."
      return
    }
    Task {
      if await AVCaptureDevice.requestAccess(for: .video) {
        camera = true
      } else {
        error = "Allow camera access for Mineki in Settings, or choose a photo from Photo Library."
      }
    }
  }

  private nonisolated static let maxPixelSize = 1200
  /// Attachments are re-encoded until they fit, so every photo uploads in a few seconds.
  nonisolated static let maxBytes = 200_000
  private nonisolated static let sides = [maxPixelSize, 1000, 800, 640]
  private nonisolated static let qualities: [CGFloat] = [0.75, 0.6, 0.5]

  nonisolated static func thumbnail(_ bytes: Data) async -> Data? {
    guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
      CGImageSourceGetCount(source) > 0,
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as CFDictionary)
    else { return nil }
    return await thumbnail(UIImage(cgImage: image))
  }

  nonisolated static func thumbnail(_ image: UIImage) async -> Data? {
    let size = image.size
    guard size.width > 0, size.height > 0 else { return nil }
    var smallest: Data?
    // Keep the full size while lowering quality, then shrink. Photos stay small
    // enough to upload quickly over a Tailscale relay.
    for side in sides {
      let scale = min(image.scale, CGFloat(side) / max(size.width, size.height))
      let bounds = CGRect(
        x: 0, y: 0, width: max(1, (size.width * scale).rounded()),
        height: max(1, (size.height * scale).rounded()))
      // Render at pixel scale and give transparent areas a white background for JPEG.
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.opaque = true
      let rendered = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
        UIColor.white.setFill()
        context.fill(bounds)
        image.draw(in: bounds)
      }
      for quality in qualities {
        guard let data = rendered.jpegData(compressionQuality: quality) else { return nil }
        if data.count <= maxBytes { return data }
        smallest = data
      }
    }
    return smallest
  }
}

private struct CameraPicker: UIViewControllerRepresentable {
  let onFinish: (UIImage?) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(onFinish) }

  func makeUIViewController(context: Context) -> UIImagePickerController {
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.delegate = context.coordinator
    return picker
  }

  func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate
  {
    let finish: (UIImage?) -> Void
    init(_ finish: @escaping (UIImage?) -> Void) { self.finish = finish }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }

    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
      finish(info[.originalImage] as? UIImage)
    }
  }
}
