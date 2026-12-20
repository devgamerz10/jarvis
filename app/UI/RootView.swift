// The whole app: Today, Clients, Money and More (Notes, Ideas, Meetings, Status), the bottom bar with the
// talk button, and the Listening screen laid over everything while a
// conversation runs. It closes itself a few seconds after Jarvis finishes.

import JarvisCore
import SwiftUI

struct RootView: View {
  @ObservedObject var store: ItemStore
  @ObservedObject var notifier: Notifier
  @ObservedObject var listener: Listener
  let speaker: Speaker
  @ObservedObject var conversation: Conversation
  @ObservedObject var metaStart: MetaStart

  @ObservedObject private var capture = AppRuntime.shared.capture
  @StateObject private var exhibitions = ExhibitionStore()
  @State private var tab: RootTab = .today
  /// Whether the last tab change went to the right along the bar.
  @State private var forward = true
  @State private var showListening = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    store: ItemStore,
    notifier: Notifier,
    listener: Listener,
    speaker: Speaker,
    conversation: Conversation,
    metaStart: MetaStart
  ) {
    _store = ObservedObject(wrappedValue: store)
    _notifier = ObservedObject(wrappedValue: notifier)
    _listener = ObservedObject(wrappedValue: listener)
    self.speaker = speaker
    _conversation = ObservedObject(wrappedValue: conversation)
    _metaStart = ObservedObject(wrappedValue: metaStart)
  }

  var body: some View {
    ZStack {
      ZStack {
        currentTab
          .id(tab)
          .transition(pageTransition)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
          BottomBar(tab: tabChoice, mood: conversation.mood, onTalk: {
            Haptic.strong()
            // A ding, not "Yes?": the microphone is open at once.
            conversation.start(cue: .ding)
          })
            .padding(.horizontal, Theme.Space.gutter)
            .padding(.bottom, Theme.Space.x8)
        }
        .accessibilityHidden(showListening)

      if showListening {
        ListeningScreen(
          conversation: conversation, listener: listener, onDismiss: hideListening,
          canStartMeeting: !runtime.recaps.isRecording,
          onScan: {
            conversation.cancel()
            hideListening()
            capture.mode = .card
          },
          onMeeting: startMeeting)
          .transition(listeningTransition)
          .zIndex(1)
      }
    }
    .animation(.easeInOut(duration: reduceMotion ? Theme.Motion.quick : 0.3), value: tab)
    .preferredColorScheme(.dark)
    .tint(Theme.accent)
    .task(id: conversation.phase) { await follow(conversation.phase) }
    // A tap on a widget lands on its page (the links are listed in JarvisApp).
    .onOpenURL { url in
      switch url.host {
      case "today": tabChoice.wrappedValue = .today
      case "money", "scan-bill": tabChoice.wrappedValue = .money
      default: break
      }
    }
    // "Scan bill" by voice or from the widget: the scanner is on the Money page.
    .onChange(of: capture.wantsBill, initial: true) { _, wanted in
      if wanted { tabChoice.wrappedValue = .money }
    }
    .sheet(item: $capture.mode) { mode in
      CaptureScreen(
        mode: mode,
        onCard: { fields, photo, back in
          // Kept as a card, not a client: most cards come from booths and visits.
          runtime.cards.add(fields, photo: photo, back: back)
          tab = .cards
        },
        onPhotoNote: { text, data in runtime.savePhotoNote(text: text, imageData: data) },
        onClose: { capture.mode = nil })
    }
  }

  private var runtime: AppRuntime { AppRuntime.shared }

  @ViewBuilder
  private var currentTab: some View {
    switch tab {
    case .today:
      TodayScreen(
        store: store, listener: listener, speaker: speaker, conversation: conversation,
        clients: runtime.clients, recaps: runtime.recaps)
    case .clients:
      ClientsScreen(store: runtime.clients, speak: { text in conversation.speakBrief(text) })
    case .money:
      MoneyScreen(store: runtime.money, capture: capture)
    case .more:
      MoreScreen(
        tab: tabChoice, recaps: runtime.recaps, cards: runtime.cards, exhibitions: exhibitions)
    case .ask:
      // Not aloud during a meeting: the answer would land in its transcript.
      AskScreen(engine: runtime.ask, speak: { if !runtime.recaps.isRecording { conversation.speakBrief($0) } })
    case .notes:
      NotesScreen(store: store, onPhotoNote: { capture.mode = .photoNote })
    case .ideas:
      IdeasScreen(store: runtime.ideas)
    case .places:
      PlacesScreen(store: runtime.places)
    case .cards:
      CardsScreen(
        store: runtime.cards,
        onScan: { capture.mode = .card },
        onMakeClient: { card in
          let client = runtime.clients.addFromCard(
            name: card.fields.name, company: card.fields.company,
            phone: card.fields.phones.first, email: card.fields.emails.first,
            address: card.fields.address)
          return "\(client.name) is in Clients."
        })
    case .exhibition:
      ExhibitionScreen(store: exhibitions, cards: runtime.cards, items: store)
    case .recaps:
      RecapsScreen(store: runtime.recaps)
    case .status:
      StatusScreen(notifier: notifier, listener: listener, metaStart: metaStart, button: runtime.glassesButton)
    }
  }

  /// Sets the tab and remembers which way along the bar it went.
  private var tabChoice: Binding<RootTab> {
    Binding(
      get: { tab },
      set: { next in
        forward = next.order >= tab.order
        if next != tab { Haptic.select() }
        tab = next
      })
  }

  /// A page arrives a few points from the side it was travelling from and settles;
  /// the page it replaces fades out quickly. With Reduce Motion both only fade.
  private var pageTransition: AnyTransition {
    if reduceMotion { return AnyTransition.opacity }
    // Each page carries its own background, so the page itself must not move or
    // the background is seen jumping. Both pages stay in place and cross-fade.
    return AnyTransition.opacity
  }

  /// Listening grows in very slightly from 98%; with Reduce Motion it only fades.
  private var listeningTransition: AnyTransition {
    if reduceMotion { return AnyTransition.opacity }
    return AnyTransition.opacity.combined(with: AnyTransition.scale(scale: 0.98))
  }

  /// Shows Listening as soon as a conversation starts, and hides it a few
  /// seconds after it returns to idle, unless the outcome needs reading. A new phase cancels the wait.
  private func follow(_ phase: Conversation.Phase) async {
    if phase != .idle {
      if !showListening {
        withAnimation(Theme.Motion.present) { showListening = true }
      }
      return
    }
    guard showListening else { return }
    // A word is being corrected: the screen stays until that is done.
    if conversation.fixing != nil { return }
    // A question, choice, answer or refusal has something to read or tap: the user closes it.
    if needsReading(conversation.lastOutcome) { return }
    try? await Task.sleep(nanoseconds: UInt64(Theme.Motion.listeningLinger * 1_000_000_000))
    if Task.isCancelled || conversation.fixing != nil { return }
    hideListening()
  }

  private func needsReading(_ outcome: Outcome?) -> Bool {
    switch outcome {
    case .askBack, .choose, .answer, .refuse: return true
    default: return false
    }
  }

  /// The meeting button on Listening: ends the command and records, on the Meetings page.
  private func startMeeting() {
    conversation.cancel()
    hideListening()
    tabChoice.wrappedValue = .recaps
    Task {
      // The microphone is let go of a moment after the cancel (see StartRecapIntent).
      try? await Task.sleep(nanoseconds: 700_000_000)
      let sentence = await runtime.recaps.start(title: nil)
      if !runtime.recaps.isRecording { conversation.speakBrief(sentence) }
    }
  }

  private func hideListening() {
    withAnimation(Theme.Motion.easeOut(Theme.Motion.quick)) { showListening = false }
  }
}

enum RootTab: Hashable {
  case today, clients, money, more
  // Reached from More; the bar keeps More lit while one of these is open.
  case notes, ideas, recaps, status, cards, places, ask, exhibition

  var barTab: RootTab {
    switch self {
    case .notes, .ideas, .recaps, .status, .cards, .places, .ask, .exhibition: return .more
    default: return self
    }
  }

  /// Left to right along the bar; the pages under More sit to its right.
  var order: Int {
    switch self {
    case .today: return 0
    case .clients: return 1
    case .money: return 2
    case .more: return 3
    default: return 4
    }
  }
}

/// The floating glass bar: two tabs each side of the mascot, who is the talk button.
private struct BottomBar: View {
  @Binding var tab: RootTab
  let mood: MascotMood
  let onTalk: () -> Void
  @Namespace private var marker

  var body: some View {
    HStack(spacing: Theme.Space.x4) {
      TabButton(title: "Today", tab: .today, selection: $tab, marker: marker)
      TabButton(title: "Clients", tab: .clients, selection: $tab, marker: marker)
      Color.clear.frame(width: TalkButton.size + Theme.Space.x8, height: Theme.Size.tab)
      TabButton(title: "Money", tab: .money, selection: $tab, marker: marker)
      TabButton(title: "More", tab: .more, selection: $tab, marker: marker)
    }
    .padding(Theme.Space.x8)
    .frame(maxWidth: .infinity)
    .glassPill()
    .overlay(alignment: .center) {
      TalkButton(mood: mood, nudge: tab.barTab, action: onTalk)
        .offset(y: -Theme.Space.x12)
    }
  }
}

private struct TabButton: View {
  let title: String
  let tab: RootTab
  @Binding var selection: RootTab
  let marker: Namespace.ID

  private var selected: Bool { selection.barTab == tab }

  var body: some View {
    Button { selection = tab } label: {
      Text(title)
        .textRole(selected ? .tabSelected : .tab)
        .foregroundStyle(selected ? Theme.text : Theme.soft)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, Theme.Space.x10)
        .frame(maxWidth: .infinity, minHeight: Theme.Size.tab)
        .background {
          // One marker that slides from tab to tab.
          if selected {
            Capsule(style: .continuous)
              .fill(Theme.Glass.flatSelected)
              .matchedGeometryEffect(id: "marker", in: marker)
          }
        }
        .contentShape(Capsule(style: .continuous))
    }
    .buttonStyle(PressStyle())
    .animation(Theme.Motion.present, value: selected)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// The mascot in the middle of the bar. Tapping him starts Jarvis listening. A soft
/// ring breathes around him, and he gives a small nod when the page changes.
private struct TalkButton: View {
  static let size: CGFloat = 64

  let mood: MascotMood
  let nudge: RootTab
  let action: () -> Void

  @State private var breathing = false
  @State private var nod = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Button(action: action) {
      ZStack {
        Circle()
          .strokeBorder(Theme.Blue.pale.opacity(breathing ? 0 : 0.55), lineWidth: 2)
          .frame(width: Self.size, height: Self.size)
          .scaleEffect(breathing ? 1.28 : 1)
        MascotView(mood: mood, size: Self.size)
          .shadow(color: Theme.Blue.mid.opacity(0.6), radius: Theme.Size.talkGlow)
          .scaleEffect(nod ? 0.92 : 1)
      }
      .frame(width: Self.size, height: Self.size)
      .contentShape(Circle())
    }
    .buttonStyle(PressStyle())
    .accessibilityLabel("Talk to Jarvis")
    .onAppear {
      guard !reduceMotion else { return }
      withAnimation(.easeOut(duration: 2.6).repeatForever(autoreverses: false)) { breathing = true }
    }
    .onChange(of: nudge) { _, _ in
      guard !reduceMotion else { return }
      withAnimation(.easeOut(duration: 0.1)) { nod = true }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        withAnimation(Theme.Motion.pop(Theme.Motion.move)) { nod = false }
      }
    }
  }
}
