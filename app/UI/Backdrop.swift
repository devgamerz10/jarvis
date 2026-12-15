// The ground of every screen: charcoal, an S-shaped ribbon of blue light with a
// small cyan glow, and two tilted rings. Positions come from the mock-ups, drawn
// on a 390 x 844 canvas and scaled to the screen. `mirrored` flips the ribbon,
// so its direction alternates between screens. The rings sway slowly; with
// Reduce Motion on, nothing moves.

import SwiftUI

/// One tilted ring, in mock-up canvas points.
struct RingSpec {
  var x: CGFloat       // left edge
  var y: CGFloat       // top edge
  var size: CGFloat
  var tilt: Double     // rotation about the horizontal axis, degrees
  var spin: Double     // rotation in the screen plane, degrees
}

enum BackdropLayout {
  case today, listening, notes, status

  /// Today and Status lean one way, Listening and Notes the other.
  var mirrored: Bool { self == .listening || self == .notes }

  var rings: [RingSpec] {
    switch self {
    case .today:
      return [
        RingSpec(x: 220, y: 110, size: 200, tilt: 62, spin: -18),
        RingSpec(x: -50, y: 520, size: 140, tilt: 58, spin: 24),
      ]
    case .listening:
      // The large ring is drawn around the mascot instead (see BigMascot).
      return [RingSpec(x: 292, y: 560, size: 120, tilt: 58, spin: 24)]
    case .notes:
      return [
        RingSpec(x: 240, y: 230, size: 190, tilt: 62, spin: -18),
        RingSpec(x: -50, y: 480, size: 130, tilt: 58, spin: 24),
      ]
    case .status:
      return [
        RingSpec(x: 240, y: 70, size: 180, tilt: 62, spin: -18),
        RingSpec(x: -40, y: 650, size: 150, tilt: 58, spin: 24),
      ]
    }
  }
}

struct Backdrop: View {
  let layout: BackdropLayout

  private static let canvas = CGSize(width: 390, height: 844)

  var body: some View {
    GeometryReader { geo in
      let sx = geo.size.width / Self.canvas.width
      let sy = geo.size.height / Self.canvas.height
      ZStack {
        Theme.ground
        Ribbon(mirrored: layout.mirrored, sx: sx, sy: sy)
        ForEach(Array(layout.rings.enumerated()), id: \.offset) { pair in
          let ring = pair.element
          TiltedRing(size: ring.size * sx, tilt: ring.tilt, spin: ring.spin)
            .position(
              x: (ring.x + ring.size / 2) * sx,
              y: (ring.y + ring.size / 2) * sy)
        }
      }
    }
    .ignoresSafeArea()
    .accessibilityHidden(true)
    .allowsHitTesting(false)
  }
}

/// Three blurred blue ellipses and a cyan glow, as in the mock-up.
private struct Ribbon: View {
  let mirrored: Bool
  let sx: CGFloat
  let sy: CGFloat

  private struct Blob {
    var x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat
    var angle: Double, blur: CGFloat, opacity: Double, cyan: Bool
  }

  // The unmirrored (Today) layout.
  private static let blobs: [Blob] = [
    Blob(x: 130, y: -140, w: 300, h: 430, angle: 32, blur: 60, opacity: 0.78, cyan: false),
    Blob(x: -110, y: 290, w: 330, h: 300, angle: 0, blur: 70, opacity: 0.65, cyan: false),
    Blob(x: 120, y: 560, w: 360, h: 380, angle: -28, blur: 70, opacity: 0.74, cyan: false),
    Blob(x: 262, y: 706, w: 150, h: 160, angle: 0, blur: 50, opacity: 0.38, cyan: true),
  ]

  var body: some View {
    ZStack {
      ForEach(Array(Self.blobs.enumerated()), id: \.offset) { pair in
        blob(pair.element)
      }
    }
  }

  private func blob(_ b: Blob) -> some View {
    // Mirroring reflects the centre across the canvas and flips the angle.
    let centreX = b.x + b.w / 2
    let x = mirrored ? 390 - centreX : centreX
    let angle = mirrored ? -b.angle : b.angle
    return Ellipse()
      .fill(b.cyan ? Theme.cyan : Theme.ribbon)
      .frame(width: b.w * sx, height: b.h * sy)
      .rotationEffect(.degrees(angle))
      .blur(radius: b.blur * min(sx, sy))
      .opacity(b.opacity)
      .position(x: x * sx, y: (b.y + b.h / 2) * sy)
  }
}

/// A glossy ring seen at an angle. The radial gradient is the mock-up's: the
/// light band sits at 56% of the half-diagonal, as CSS draws it.
struct TiltedRing: View {
  let size: CGFloat
  let tilt: Double
  let spin: Double

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var swaying = false

  private static let perspectiveDepth: CGFloat = 700

  private var gradient: RadialGradient {
    RadialGradient(
      stops: [
        .init(color: .clear, location: 0.44),
        .init(color: Theme.Blue.deep, location: 0.46),
        .init(color: Theme.Blue.mid, location: 0.51),
        .init(color: Theme.Blue.pale, location: 0.56),
        .init(color: Theme.Blue.mid, location: 0.61),
        .init(color: Theme.Blue.deep, location: 0.66),
        .init(color: .clear, location: 0.68),
      ],
      center: .center,
      startRadius: 0,
      endRadius: size * 0.7071)
  }

  var body: some View {
    Circle()
      .fill(gradient)
      .frame(width: size, height: size)
      .rotationEffect(.degrees(spin + (swaying ? 6 : 0)))
      .rotation3DEffect(
        .degrees(tilt + (swaying ? 5 : 0)),
        axis: (x: 1, y: 0, z: 0),
        perspective: size / Self.perspectiveDepth)
      .shadow(color: Theme.Glass.shadow, radius: Theme.Size.ringShadow, y: Theme.Size.ringShadowDrop)
      .offset(y: swaying ? -Theme.Size.ringSway : 0)
      .onAppear { startSway() }
      .onChange(of: reduceMotion) { _, _ in startSway() }
  }

  private func startSway() {
    if reduceMotion {
      var still = Transaction()
      still.disablesAnimations = true
      withTransaction(still) { swaying = false }
      return
    }
    withAnimation(.easeInOut(duration: Theme.Motion.drift).repeatForever(autoreverses: true)) {
      swaying = true
    }
  }
}
