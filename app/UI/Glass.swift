// The one panel recipe: translucent material, a faint diagonal sheen, a bright
// top edge and one soft shadow beneath. With Reduce Transparency on, the panel
// is solid. Things inside a panel use flat fills, never a second glass layer.

import SwiftUI

struct GlassSurface<S: InsettableShape>: View {
  let shape: S
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    ZStack {
      // A blurred shape pushed down, so the shadow sits under the panel, not around it.
      shape
        .fill(Theme.Glass.shadow)
        .padding(.horizontal, Theme.Space.x12)
        .offset(y: Theme.Size.shadowDrop)
        .blur(radius: Theme.Size.shadowBlur)
        .opacity(0.6)
      if reduceTransparency {
        shape.fill(Theme.Glass.solid)
      } else {
        shape.fill(.ultraThinMaterial)
        shape.fill(Self.sheen)
      }
      shape.strokeBorder(Self.edge, lineWidth: 1)
    }
  }

  static var sheen: LinearGradient {
    LinearGradient(
      stops: [
        .init(color: Theme.Glass.sheenTop, location: 0),
        .init(color: Theme.Glass.sheenMid, location: 0.45),
        .init(color: Theme.Glass.sheenEnd, location: 1),
      ],
      startPoint: .topLeading,
      endPoint: .bottomTrailing)
  }

  static var edge: LinearGradient {
    LinearGradient(
      colors: [Theme.Glass.edgeTop, Theme.Glass.edge],
      startPoint: .top,
      endPoint: .center)
  }
}

extension View {
  /// A glass card with the card radius.
  func glassPanel() -> some View {
    background(GlassSurface(shape: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)))
  }

  /// A glass pill (chips on the backdrop, the bottom bar, the mascot line).
  func glassPill() -> some View {
    background(GlassSurface(shape: Capsule(style: .continuous)))
  }
}

extension View {
  /// A List row with no system background, no separator, the screen gutter at
  /// the sides and `below` points of space under it.
  func bareRow(below: CGFloat = 0) -> some View {
    listRowInsets(EdgeInsets(top: 0, leading: Theme.Space.gutter, bottom: below, trailing: Theme.Space.gutter))
      .listRowBackground(Color.clear)
      .listRowSeparator(.hidden)
  }

  /// A List row drawn as one slice of a glass card. `divider` is how far in the line
  /// above the row starts; nil for no line.
  func cardRow(
    _ part: CardPart, below: CGFloat = Theme.Space.x14, divider: CGFloat? = Theme.Space.x18
  ) -> some View {
    background(GlassSlice(part: part, divider: divider))
      .bareRow(below: part.roundsBottom ? below : 0)
  }

  /// The settings every list screen shares: plain, see-through, tight rows.
  func bareList() -> some View {
    listStyle(.plain)
      .scrollContentBackground(.hidden)
      .environment(\.defaultMinListRowHeight, 0)
  }
}

/// A small glass label that sits on the backdrop ("Glasses connected").
struct GlassChip: View {
  let text: String

  var body: some View {
    Text(text)
      .textRole(.chip)
      .foregroundStyle(Theme.text)
      .padding(.vertical, Theme.Space.x6)
      .padding(.horizontal, Theme.Space.x12)
      .glassPill()
  }
}

/// A solid accent label that sits inside a panel ("Reminder").
struct AccentChip: View {
  let text: String

  var body: some View {
    Text(text)
      .textRole(.chip)
      .foregroundStyle(Theme.onAccent)
      .padding(.vertical, Theme.Space.x4)
      .padding(.horizontal, Theme.Space.x10)
      .background(Capsule(style: .continuous).fill(Theme.accent))
  }
}

/// Where a row sits in a card made of several list rows.
enum CardPart {
  case only, first, middle, last

  static func of(index: Int, count: Int) -> CardPart {
    if count <= 1 { return .only }
    if index == 0 { return .first }
    if index == count - 1 { return .last }
    return .middle
  }

  var roundsTop: Bool { self == .only || self == .first }
  var roundsBottom: Bool { self == .only || self == .last }
}

/// One row's slice of a glass card. List rows cannot share a background, so each
/// row draws the full card shape taller than itself and clips away the parts that
/// belong to its neighbours; stacked, the slices read as one card.
struct GlassSlice: View {
  let part: CardPart
  var divider: CGFloat? = Theme.Space.x18
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
  }

  var body: some View {
    GeometryReader { geo in
      let reach = Theme.Radius.card * 2
      let above: CGFloat = part.roundsTop ? 0 : reach
      let below: CGFloat = part.roundsBottom ? 0 : reach
      ZStack {
        if reduceTransparency {
          shape.fill(Theme.Glass.solid)
        } else {
          // Not the blur: each row would blur its own piece of the backdrop, in its own shade.
          shape.fill(Theme.Glass.rows)
          shape.fill(Theme.Glass.sheenMid)
        }
        shape.strokeBorder(part.roundsTop ? Theme.Glass.edgeTop : Theme.Glass.edge, lineWidth: 1)
      }
      .frame(width: geo.size.width, height: geo.size.height + above + below)
      .offset(y: -above)
    }
    .clipped()
    .overlay(alignment: .top) {
      if !part.roundsTop, let divider {
        Rectangle()
          .fill(Theme.Glass.divider)
          .frame(height: Theme.Size.hairline)
          .padding(.leading, divider)
          .padding(.trailing, Theme.Space.x18)
      }
    }
    .background {
      if part.roundsBottom {
        shape
          .fill(Theme.Glass.shadow)
          .padding(.horizontal, Theme.Space.x12)
          .offset(y: Theme.Size.shadowDrop)
          .blur(radius: Theme.Size.shadowBlur)
          .opacity(0.6)
      }
    }
  }
}
