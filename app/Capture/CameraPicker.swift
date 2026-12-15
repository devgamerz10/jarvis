// The phone camera, wrapped for SwiftUI. Where there is no camera (the
// simulator), the photo library opens instead.

import SwiftUI
import UIKit

struct CameraPicker: UIViewControllerRepresentable {
  /// The photo taken, or nil when the person cancelled.
  let onFinish: (UIImage?) -> Void

  static var hasCamera: Bool {
    UIImagePickerController.isSourceTypeAvailable(.camera)
  }

  func makeUIViewController(context: Context) -> UIImagePickerController {
    let picker = UIImagePickerController()
    picker.sourceType = Self.hasCamera ? .camera : .photoLibrary
    picker.delegate = context.coordinator
    return picker
  }

  func updateUIViewController(_ picker: UIImagePickerController, context: Context) {
    context.coordinator.onFinish = onFinish
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(onFinish: onFinish)
  }

  @MainActor
  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    var onFinish: (UIImage?) -> Void

    init(onFinish: @escaping (UIImage?) -> Void) {
      self.onFinish = onFinish
    }

    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
      onFinish(info[.originalImage] as? UIImage)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
      onFinish(nil)
    }
  }
}
