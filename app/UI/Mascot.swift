// The mascot in his five moods: small beside one line of news on most
// screens, large inside a glowing sphere on Listening. Moods cross-fade.

import SwiftUI

/// The image asset for each mood. A free function, not an extension, so it
/// cannot clash with anything the voice layer adds to MascotMood.
private func mascotAsset(_ mood: MascotMood) -> String {
  switch mood {
  case .calm: return "MascotCalm"
  case .think: return "MascotThink"
  case .happy: return "MascotHappy"
  case .oops: return "MascotOops"
  case .sleep: return "MascotSleep"
  }
}

/// The mood image, cross-faded when the mood changes.
private struct MoodImage: View {
  let mood: MascotMood

  var body: some View {
    let asset = mascotAsset(mood)
    ZStack {
      Image(asset)
        .resizable()
        .scaledToFill()
        .id(asset)
        .transition(.opacity)
    }
    .animation(Theme.Motion.easeOut(Theme.Motion.quick), value: asset)
  }
}

/// The small mascot: his face in a blue sphere with a fine edge.
struct MascotView: View {
  let mood: MascotMood
  var size: CGFloat = Theme.Size.smallMascot

  private var sphere: RadialGradient {
    RadialGradient(
      stops: [
        .init(color: Theme.Blue.sphereLightSmall, location: 0),
        .init(color: Theme.Blue.sphere, location: 0.6),
        .init(color: Theme.Blue.sphereDark, location: 1),
      ],
      center: UnitPoint(x: 0.36, y: 0.26),
      startRadius: 0,
      endRadius: size * 0.75)
  }

  var body: some View {
    ZStack {
      Circle().fill(sphere)
      MoodImage(mood: mood)
        .frame(width: size, height: size)
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
    .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
    .accessibilityHidden(true)
  }
}

/// The glass strip with the small mascot and one sentence of news.
struct MascotLine: View {
  let mood: MascotMood
  let text: String

  @State private var arrived = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: Theme.Space.x12) {
      MascotView(mood: mood)
        .scaleEffect(arrived || reduceMotion ? 1 : 0.6)
        .onAppear {
          withAnimation(Theme.Motion.pop(Theme.Motion.page).delay(0.1)) { arrived = true }
        }
      Text(text)
        .textRole(.line)
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentTransition(.opacity)
        .animation(Theme.Motion.easeOut(Theme.Motion.move), value: text)
    }
    .padding(.vertical, Theme.Space.x6)
    .padding(.leading, Theme.Space.x6)
    .padding(.trailing, Theme.Space.x18)
    .glassPill()
    .accessibilityElement(children: .combine)
  }
}

/// The large mascot for Listening: glow halo, a fine ring, the sphere, a tilted
/// orbit ring behind him and a soft shadow on the ground below.
struct BigMascot: View {
  let mood: MascotMood
  let label: String

  private let size = Theme.Size.bigMascot

  private var glow: RadialGradient {
    RadialGradient(
      stops: [
        .init(color: Color(red: 150 / 255, green: 175 / 255, blue: 1).opacity(0.85), location: 0),
        .init(color: Color(red: 90 / 255, green: 125 / 255, blue: 1).opacity(0.55), location: 0.34),
        .init(color: Theme.cyan.opacity(0.22), location: 0.54),
        .init(color: Theme.cyan.opacity(0), location: 0.70),
      ],
      center: .center,
      startRadius: 0,
      endRadius: (size + Theme.Size.bigMascotGlow * 2) * 0.7071)
  }

  private var sphere: RadialGradient {
    RadialGradient(
      stops: [
        .init(color: Theme.Blue.sphereLight, location: 0),
        .init(color: Theme.Blue.sphere, location: 0.38),
        .init(color: Theme.Blue.sphereDark, location: 0.70),
        .init(color: Theme.Blue.sphereEdge, location: 1),
      ],
      center: UnitPoint(x: 0.36, y: 0.26),
      startRadius: 0,
      endRadius: size * 0.75)
  }

  var body: some View {
    let inner = size - Theme.Size.bigMascotInset * 2
    ZStack {
      TiltedRing(size: Theme.Size.orbitRing, tilt: 72, spin: -12)
      Circle()
        .fill(glow)
        .frame(width: size + Theme.Size.bigMascotGlow * 2, height: size + Theme.Size.bigMascotGlow * 2)
        .blur(radius: Theme.Size.glowBlur)
      Ellipse()
        .fill(Theme.Glass.shadow)
        .frame(width: Theme.Size.mascotShadowWidth, height: Theme.Size.mascotShadowHeight)
        .blur(radius: Theme.Space.x4)
        .offset(y: size / 2 + Theme.Space.x4)
      Circle()
        .strokeBorder(Theme.accent.opacity(0.22), lineWidth: 1)
        .frame(width: size, height: size)
      ZStack {
        Circle().fill(sphere)
        MoodImage(mood: mood)
          .frame(width: inner + Theme.Space.x12, height: inner + Theme.Space.x12)
          .offset(y: Theme.Space.x12)
      }
      .frame(width: inner, height: inner)
      .clipShape(Circle())
      .shadow(color: Theme.Blue.mid.opacity(0.7), radius: Theme.Size.sphereGlow)
    }
    .frame(width: size, height: size)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
  }
}
