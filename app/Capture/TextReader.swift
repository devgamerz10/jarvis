// On-device text recognition with Vision. Nothing leaves the phone.

import JarvisCore
import UIKit
import Vision

enum TextReader {
  /// The recognised lines, top to bottom. With `mergingRows`, pieces of text
  /// that sit side by side on one row are joined left to right, so a bill's
  /// "Total" and "450.00" become one line. Empty when nothing could be read.
  static func lines(in image: UIImage, mergingRows: Bool) async -> [String] {
    await rows(in: image, mergingRows: mergingRows).map(\.text)
  }

  /// The same lines, each with its height as a share of the page, so a bill's
  /// shop name can be told by its size.
  static func receiptLines(in image: UIImage) async -> [ReceiptLine] {
    await rows(in: image, mergingRows: true).map { ReceiptLine($0.text, height: Double($0.height)) }
  }

  private static func rows(in image: UIImage, mergingRows: Bool) async -> [Row] {
    guard let cgImage = image.cgImage else { return [] }
    let orientation = visionOrientation(image.imageOrientation)
    return await Task.detached(priority: .userInitiated) {
      TextReader.recognise(cgImage, orientation: orientation, mergingRows: mergingRows)
    }.value
  }

  private struct Row {
    let text: String
    let height: CGFloat
  }

  private struct Piece {
    let text: String
    let box: CGRect  // Vision's normalised box, origin at the bottom left
  }

  private static func recognise(_ cgImage: CGImage, orientation: CGImagePropertyOrientation, mergingRows: Bool) -> [Row] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
    do {
      try handler.perform([request])
    } catch {
      return []
    }

    let pieces: [Piece] = (request.results ?? []).compactMap { observation in
      guard let candidate = observation.topCandidates(1).first else { return nil }
      let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
      return text.isEmpty ? nil : Piece(text: text, box: observation.boundingBox)
    }
    // Higher on the page first (larger y in Vision's space), then left to right.
    let ordered = pieces.sorted { a, b in
      if abs(a.box.midY - b.box.midY) > 0.0001 { return a.box.midY > b.box.midY }
      return a.box.minX < b.box.minX
    }
    guard mergingRows else { return ordered.map { Row(text: $0.text, height: $0.box.height) } }

    var rows: [[Piece]] = []
    for piece in ordered {
      if let anchor = rows.last?.first,
        abs(anchor.box.midY - piece.box.midY) < min(anchor.box.height, piece.box.height) * 0.5 {
        rows[rows.count - 1].append(piece)
      } else {
        rows.append([piece])
      }
    }
    return rows.map { row in
      Row(
        text: row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " "),
        height: row.map { $0.box.height }.max() ?? 0)
    }
  }

  private static func visionOrientation(_ orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
    switch orientation {
    case .up: return .up
    case .upMirrored: return .upMirrored
    case .down: return .down
    case .downMirrored: return .downMirrored
    case .left: return .left
    case .leftMirrored: return .leftMirrored
    case .right: return .right
    case .rightMirrored: return .rightMirrored
    @unknown default: return .up
    }
  }
}

/// Photos are redrawn upright and no larger than needed before reading or
/// saving: smaller files, and Vision sees the text the right way up.
enum PhotoPrep {
  private static let longestSide: CGFloat = 2048

  static func upright(_ image: UIImage) -> UIImage {
    let size = image.size
    guard size.width > 0, size.height > 0 else { return image }
    let shrink = min(1, longestSide / max(size.width, size.height))
    let target = CGSize(width: (size.width * shrink).rounded(), height: (size.height * shrink).rounded())
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: target, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: target))
    }
  }

  static func jpeg(_ image: UIImage) -> Data {
    image.jpegData(compressionQuality: 0.8) ?? Data()
  }
}
