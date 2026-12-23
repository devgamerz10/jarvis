// One set of design tokens for every screen. No screen uses a size, radius,
// gap, colour or duration that is not named here.

import SwiftUI

enum Theme {
  // MARK: Colours

  static let ground = Color(hex: 0x15171B)        // charcoal
  static let ribbon = Color(hex: 0x0A14FF)        // electric blue light
  static let cyan = Color(hex: 0x29D3E6)
  static let accent = Color(hex: 0xC4CEFF)        // the single accent
  static let text = Color.white
  static let soft = Color(hex: 0xD5DBFA)
  static let muted = Color(hex: 0xAEB8E8)
  static let warning = Color(hex: 0xFFD08A)       // overdue, near a limit
  static let good = Color(hex: 0x8FE3B5)          // working, new
  static let onAccent = Color(hex: 0x030B1F)      // dark text on the accent

  /// The blues of the rings, the mascot sphere and the talk button.
  enum Blue {
    static let deep = Color(hex: 0x0B1FB0)
    static let mid = Color(hex: 0x3D5BFF)
    static let pale = Color(hex: 0xDDE3FF)
    static let sphereLight = Color(hex: 0x6F86FF)
    static let sphereLightSmall = Color(hex: 0x8FA2FF)
    static let sphere = Color(hex: 0x2F4BFF)
    static let sphereDark = Color(hex: 0x0C1FB5)
    static let sphereEdge = Color(hex: 0x030B4A)
    static let trackPast = Color(hex: 0x02082B)
  }

  /// Who said what: solid colours, so each person keeps one colour on every screen.
  enum Voice {
    static let mine = Color(hex: 0x2438E8)       // your bubble and card
    static let mineSoft = Color(hex: 0xE3E8FF)
    static let theirs = Color(hex: 0x232A4D)
    static let sheet = Color(hex: 0x1C2348)
    static let tile = Color(hex: 0x2F3866)
    static let dash = Color(hex: 0x8F9BD6)
    static let unread = Color(hex: 0x8F9BD6)
    static let onPerson = Color(hex: 0x03222A)

    /// Everyone but you, in the order they first spoke.
    static let people = [Theme.cyan, Color(hex: 0xFFD08A), Color(hex: 0x8FE3B5), Color(hex: 0xF3A6D8)]
    static func person(_ id: Int) -> Color { people[max(0, id - 1) % people.count] }
  }

  /// Glass panel parts.
  enum Glass {
    static let sheenTop = Color.white.opacity(0.22)
    static let sheenMid = Color.white.opacity(0.06)
    static let sheenEnd = Color.white.opacity(0.10)
    static let edgeTop = Color.white.opacity(0.55)
    static let edge = Color.white.opacity(0.26)
    static let divider = Color.white.opacity(0.12)
    static let shadow = Color(red: 0, green: 0, blue: 30.0 / 255.0).opacity(0.7)
    /// Used instead of the material when Reduce Transparency is on.
    static let solid = Color(hex: 0x1F2650)
    /// Behind the rows of a list card: one even colour, so no row looks lighter than the next.
    static let rows = Color(hex: 0x1F2650).opacity(0.82)
    /// Flat fills for things that sit inside a panel (never glass on glass).
    static let flat = Color.white.opacity(0.12)
    static let flatSelected = Color.white.opacity(0.16)
    static let track = Color.white.opacity(0.18)
  }

  // MARK: Shape

  enum Radius {
    static let card: CGFloat = 24
    static let inner: CGFloat = 12
  }

  // MARK: Spacing (the dev-ui list, plus the mock-up's 16, 22 and 32)

  enum Space {
    static let x4: CGFloat = 4
    static let x6: CGFloat = 6
    static let x8: CGFloat = 8
    static let x10: CGFloat = 10
    static let x12: CGFloat = 12
    static let x13: CGFloat = 13
    static let x14: CGFloat = 14
    static let x16: CGFloat = 16
    static let x18: CGFloat = 18
    static let x20: CGFloat = 20
    static let x22: CGFloat = 22
    static let x32: CGFloat = 32
    /// Side margin of every screen.
    static let gutter: CGFloat = 20
  }

  // MARK: Sizes

  enum Size {
    static let touch: CGFloat = 44          // smallest touch target
    static let control: CGFloat = 46        // buttons at the foot of a card
    static let tab: CGFloat = 48
    static let talk: CGFloat = 52
    static let talkIcon: CGFloat = 24
    static let controlIcon: CGFloat = 17     // icons inside small buttons
    static let smallMascot: CGFloat = 44
    static let bigMascot: CGFloat = 232
    static let bigMascotGlow: CGFloat = 70   // how far the glow reaches past the mascot
    static let bigMascotInset: CGFloat = 12  // sphere inside its ring
    static let orbitRing: CGFloat = 360
    static let mascotShadowWidth: CGFloat = 180
    static let mascotShadowHeight: CGFloat = 26
    static let track: CGFloat = 22
    static let trackBar: CGFloat = 4
    static let nowDot: CGFloat = 14
    static let nextDot: CGFloat = 11
    static let itemDot: CGFloat = 9
    static let pastDot: CGFloat = 7
    static let hairline: CGFloat = 0.5
    static let glowBlur: CGFloat = 14
    static let sphereGlow: CGFloat = 40      // light around the large sphere
    static let talkGlow: CGFloat = 12        // light around the talk button
    static let ringShadow: CGFloat = 11
    static let ringShadowDrop: CGFloat = 22
    static let ringSway: CGFloat = 8         // how far a ring drifts, points
    static let shadowBlur: CGFloat = 18
    static let shadowDrop: CGFloat = 18
  }

  // MARK: Type (system rounded, weights 400/500/600, scaled with Dynamic Type)

  enum TextRole {
    case display      // Today headline
    case title        // Notes, Status
    case spoken       // words heard on Listening
    case cardTitle    // outcome title
    case rowTitle
    case body         // note text
    case time         // time column
    case button
    case tab
    case tabSelected
    case line        // the mascot's one line
    case label        // date, phase label
    case status       // "Overdue", "Connected"
    case meta
    case chip
    case page         // a meeting's title
    case reading      // the sentence to read aloud
    case promise      // a promise card's text and day
    case speech       // what someone said, in a bubble
    case name         // a person's name

    var size: CGFloat {
      switch self {
      case .display: return 30
      case .title: return 28
      case .spoken: return 21
      case .cardTitle: return 16
      case .rowTitle: return 14.5
      case .body: return 14
      case .time: return 13.5
      case .button: return 13.5
      case .tab, .tabSelected: return 13
      case .line: return 13
      case .label, .status: return 12.5
      case .meta: return 12
      case .chip: return 11.5
      case .page: return 34
      case .reading: return 30
      case .promise: return 20
      case .speech: return 17
      case .name: return 15
      }
    }

    var weight: Font.Weight {
      switch self {
      case .display, .title, .spoken, .cardTitle, .rowTitle, .time, .button, .chip, .status, .tabSelected:
        return .semibold
      case .line, .label:
        return .medium
      case .page, .promise, .name:
        return .bold
      case .reading:
        return .semibold
      case .body, .tab, .meta, .speech:
        return .regular
      }
    }

    /// The Dynamic Type style each role grows with.
    var style: Font.TextStyle {
      switch self {
      case .display, .title, .page, .reading: return .title
      case .promise: return .title3
      case .speech, .name: return .body
      case .spoken: return .title3
      case .cardTitle: return .headline
      case .rowTitle, .body: return .body
      case .time, .button, .tab, .tabSelected, .line: return .subheadline
      case .label, .status, .meta: return .footnote
      case .chip: return .caption
      }
    }

    /// Tight tracking on the large lines only (-0.025em and -0.015em).
    var tracking: CGFloat {
      switch self {
      case .display, .title, .page: return -0.025 * size
      case .spoken: return -0.015 * size
      default: return 0
      }
    }

    /// Extra space between lines, matching the mock-up's line heights
    /// (the system face already sets about 1.2).
    var lineSpacing: CGFloat {
      switch self {
      case .spoken, .line: return 0.15 * size
      case .body, .speech, .reading: return 0.25 * size
      default: return 0
      }
    }
  }

  // MARK: Motion (the two dev-ui curves and three lengths)

  enum Motion {
    static let quick: Double = 0.18
    static let move: Double = 0.42
    static let page: Double = 0.56
    /// One slow sway of a ring, there and back.
    static let drift: Double = 14
    /// The Listening screen closes this long after Jarvis stops speaking.
    static let listeningLinger: Double = 4

    /// Fast start, long soft landing: cubic-bezier(.16, 1, .3, 1).
    static func easeOut(_ duration: Double) -> Animation {
      .timingCurve(0.16, 1, 0.3, 1, duration: duration)
    }

    /// Slight overshoot for small things that pop: cubic-bezier(.34, 1.4, .64, 1).
    static func pop(_ duration: Double) -> Animation {
      .timingCurve(0.34, 1.4, 0.64, 1, duration: duration)
    }

    /// For anything touched: a spring with no visible bounce.
    static let press = Animation.spring(response: quick * 1.5, dampingFraction: 0.9)
    static let present = Animation.spring(response: move, dampingFraction: 0.92)
  }
}

// MARK: - Helpers

extension Color {
  init(hex: UInt32) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255.0,
      green: Double((hex >> 8) & 0xFF) / 255.0,
      blue: Double(hex & 0xFF) / 255.0)
  }
}

/// Sets a text role: rounded system face, scaled with Dynamic Type, tabular digits.
private struct RoleFont: ViewModifier {
  let role: Theme.TextRole
  @ScaledMetric private var size: CGFloat

  init(role: Theme.TextRole) {
    self.role = role
    _size = ScaledMetric(wrappedValue: role.size, relativeTo: role.style)
  }

  func body(content: Content) -> some View {
    content
      .font(Font.system(size: size, weight: role.weight, design: .rounded).monospacedDigit())
      .tracking(role.tracking)
      .lineSpacing(role.lineSpacing)
  }
}

extension View {
  func textRole(_ role: Theme.TextRole) -> some View {
    modifier(RoleFont(role: role))
  }
}

/// Every button: shrinks a little while pressed, or dims under Reduce Motion.
struct PressStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
      .opacity(configuration.isPressed && reduceMotion ? 0.7 : 1)
      .animation(Theme.Motion.press, value: configuration.isPressed)
      .onChange(of: configuration.isPressed) { _, pressed in
        if pressed { Haptic.press() }
      }
  }
}
