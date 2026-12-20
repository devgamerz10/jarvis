// Small pieces of the capture screen: the top bar, the photo, a field row and
// the foot buttons. Sizes, colours and type all come from Theme.

import SwiftUI
import UIKit

/// The small mascot with one line of status, and the Close button.
struct CaptureTopBar: View {
  let mood: MascotMood
  let line: String
  let onClose: () -> Void

  var body: some View {
    HStack(spacing: Theme.Space.x10) {
      MascotView(mood: mood)
      Text(line)
        .textRole(.label)
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
      Button(action: onClose) {
        Text("Close")
          .textRole(.button)
          .foregroundStyle(Theme.text)
          .padding(.horizontal, Theme.Space.x14)
          .frame(minHeight: Theme.Size.touch)
          .glassPill()
          .contentShape(Capsule(style: .continuous))
      }
      .buttonStyle(PressStyle())
    }
  }
}

/// The photo, or an empty slot before one is taken. A small spinner sits on it while reading.
struct CapturePhotoSlot: View {
  let photo: UIImage?
  let aspect: CGFloat
  let isReading: Bool
  let label: String

  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
  }

  var body: some View {
    Color.clear
      .aspectRatio(aspect, contentMode: .fit)
      .frame(maxWidth: .infinity)
      .overlay {
        if let photo {
          Image(uiImage: photo)
            .resizable()
            .scaledToFill()
        } else {
          VStack(spacing: Theme.Space.x8) {
            Image(systemName: "camera")
              .font(.system(size: Theme.Size.talkIcon, weight: .regular))
            Text("No photo yet")
              .textRole(.label)
          }
          .foregroundStyle(Theme.soft)
        }
      }
      .overlay {
        if isReading {
          ProgressView()
            .tint(Theme.text)
            .frame(width: Theme.Size.touch, height: Theme.Size.touch)
            .background(Circle().fill(Theme.Glass.solid))
        }
      }
      .background(shape.fill(Theme.Glass.flat))
      .clipShape(shape)
      .overlay(shape.strokeBorder(Theme.Glass.edge, lineWidth: 1))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(photo == nil ? "No photo yet" : label)
      .accessibilityValue(readingValue)
  }

  private var readingValue: String {
    isReading ? "Reading" : ""
  }
}

/// A hairline between rows inside a panel.
struct CaptureDivider: View {
  var body: some View {
    Rectangle()
      .fill(Theme.Glass.divider)
      .frame(height: Theme.Size.hairline)
  }
}

/// One labelled row inside a panel: the label on the left, the value on the right.
struct CaptureRow<Value: View>: View {
  let label: String
  @ViewBuilder let value: Value

  var body: some View {
    HStack(spacing: Theme.Space.x12) {
      Text(label)
        .textRole(.label)
        .foregroundStyle(Theme.muted)
        .fixedSize()
      Spacer(minLength: Theme.Space.x8)
      value
    }
    .frame(minHeight: Theme.Size.touch)
    .padding(.vertical, Theme.Space.x4)
  }
}

/// An editable text value for a CaptureRow.
struct CaptureTextField: View {
  let label: String
  @Binding var text: String
  var keyboard: UIKeyboardType = .default
  var content: UITextContentType? = nil
  var capitalization: TextInputAutocapitalization = .words
  /// Lets a long value (an address) wrap to up to three lines instead of clipping.
  var wraps = false

  var body: some View {
    TextField(label, text: $text, prompt: Text("Add").foregroundStyle(Theme.muted), axis: wraps ? .vertical : .horizontal)
      .lineLimit(wraps ? 1...3 : 1...1)
      .textRole(.rowTitle)
      .foregroundStyle(Theme.text)
      .multilineTextAlignment(.trailing)
      .keyboardType(keyboard)
      .textContentType(content)
      .textInputAutocapitalization(capitalization)
      .autocorrectionDisabled()
      .frame(minHeight: Theme.Size.touch)
  }
}

/// The look of a foot button: the accent for the main action, a flat fill otherwise.
struct CaptureButtonLabel: View {
  let title: String
  let symbol: String?
  let isMain: Bool
  var isEnabled = true

  var body: some View {
    HStack(spacing: Theme.Space.x8) {
      if let symbol {
        Image(systemName: symbol)
          .font(.system(size: Theme.Size.controlIcon, weight: .semibold))
          .accessibilityHidden(true)
      }
      Text(title)
        .textRole(.button)
    }
    .foregroundStyle(isMain ? Theme.onAccent : Theme.text)
    .frame(maxWidth: .infinity, minHeight: Theme.Size.control)
    .background(
      RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
        .fill(isMain ? Theme.accent : Theme.Glass.flatSelected))
    .opacity(isEnabled ? 1 : 0.45)
    .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous))
  }
}
