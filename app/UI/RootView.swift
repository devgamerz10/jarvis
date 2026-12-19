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
  @State private var tab: RootTab = .today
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
          .transition(AnyTransition.opacity)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
          BottomBar(tab: $tab, onTalk: { conversation.start() })
            .padding(.horizontal, Theme.Space.gutter)
            .padding(.bottom, Theme.Space.x8)
        }
        .accessibilityHidden(showListening)

      if showListening {
        ListeningScreen(conversation: conversation, listener: listener, onDismiss: hideListening)
          .transition(listeningTransition)
          .zIndex(1)
      }
    }
    .animation(Theme.Motion.easeOut(Theme.Motion.quick), value: tab)
    .preferredColorScheme(.dark)
    .tint(Theme.accent)
    .task(id: conversation.phase) { await follow(conversation.phase) }
    .sheet(item: $capture.mode) { mode in
      CaptureScreen(
        mode: mode,
        onCard: { fields, photo, back in
          // Kept as a card, not a client: most cards come from booths and visits.
          runtime.cards.add(fields, photo: photo, back: back)
          tab = .cards
        },
        onBill: { paise, merchant, date, isBusiness in
          runtime.money.addFromBill(totalPaise: paise, merchant: merchant, date: date, isBusiness: isBusiness)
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
      TodayScreen(store: store, listener: listener, speaker: speaker, conversation: conversation)
    case .clients:
      ClientsScreen(store: runtime.clients, speak: { text in conversation.speakBrief(text) })
    case .money:
      MoneyScreen(store: runtime.money)
    case .more:
      MoreScreen(tab: $tab, recaps: runtime.recaps, cards: runtime.cards, onCapture: { capture.mode = $0 })
    case .notes:
      NotesScreen(store: store)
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
    case .recaps:
      RecapsScreen(store: runtime.recaps)
    case .status:
      StatusScreen(notifier: notifier, listener: listener, metaStart: metaStart, button: runtime.glassesButton)
    }
  }

  /// Listening grows in very slightly from 98%; with Reduce Motion it only fades.
  private var listeningTransition: AnyTransition {
    if reduceMotion { return AnyTransition.opacity }
    return AnyTransition.opacity.combined(with: AnyTransition.scale(scale: 0.98))
  }

  /// Shows Listening as soon as a conversation starts, and hides it a few
  /// seconds after it returns to idle. A new phase cancels the wait.
  private func follow(_ phase: Conversation.Phase) async {
    if phase != .idle {
      if !showListening {
        withAnimation(Theme.Motion.present) { showListening = true }
      }
      return
    }
    guard showListening else { return }
    try? await Task.sleep(nanoseconds: UInt64(Theme.Motion.listeningLinger * 1_000_000_000))
    if Task.isCancelled { return }
    hideListening()
  }

  private func hideListening() {
    withAnimation(Theme.Motion.easeOut(Theme.Motion.quick)) { showListening = false }
  }
}

enum RootTab: Hashable {
  case today, clients, money, more
  // Reached from More; the bar keeps More lit while one of these is open.
  case notes, ideas, recaps, status, cards, places

  var barTab: RootTab {
    switch self {
    case .notes, .ideas, .recaps, .status, .cards, .places: return .more
    default: return self
    }
  }
}

/// The floating glass bar: three tabs and the talk button.
private struct BottomBar: View {
  @Binding var tab: RootTab
  let onTalk: () -> Void

  var body: some View {
    HStack(spacing: Theme.Space.x4) {
      TabButton(title: "Today", tab: .today, selection: $tab)
      TabButton(title: "Clients", tab: .clients, selection: $tab)
      TabButton(title: "Money", tab: .money, selection: $tab)
      TabButton(title: "More", tab: .more, selection: $tab)
      Spacer(minLength: Theme.Space.x4)
      TalkButton(action: onTalk)
    }
    .padding(Theme.Space.x8)
    .glassPill()
  }
}

private struct TabButton: View {
  let title: String
  let tab: RootTab
  @Binding var selection: RootTab

  private var selected: Bool { selection.barTab == tab }

  var body: some View {
    Button { selection = tab } label: {
      Text(title)
        .textRole(selected ? .tabSelected : .tab)
        .foregroundStyle(selected ? Theme.text : Theme.soft)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(.horizontal, Theme.Space.x12)
        .frame(minHeight: Theme.Size.tab)
        .background(
          Capsule(style: .continuous)
            .fill(selected ? Theme.Glass.flatSelected : Color.clear))
        .contentShape(Capsule(style: .continuous))
    }
    .buttonStyle(PressStyle())
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// The round blue talk button: does the same as "Hey Meta, start Jarvis".
private struct TalkButton: View {
  let action: () -> Void

  private var fill: RadialGradient {
    RadialGradient(
      stops: [
        .init(color: Theme.Blue.pale, location: 0),
        .init(color: Theme.Blue.mid, location: 0.55),
        .init(color: Theme.Blue.deep, location: 1),
      ],
      center: UnitPoint(x: 0.35, y: 0.30),
      startRadius: 0,
      endRadius: Theme.Size.talk * 0.75)
  }

  var body: some View {
    Button(action: action) {
      Image(systemName: "mic")
        .font(.system(size: Theme.Size.talkIcon, weight: .semibold))
        .foregroundStyle(Theme.onAccent)
        .frame(width: Theme.Size.talk, height: Theme.Size.talk)
        .background(Circle().fill(fill))
        .shadow(color: Theme.Blue.mid.opacity(0.55), radius: Theme.Size.talkGlow)
    }
    .buttonStyle(PressStyle())
    .accessibilityLabel("Talk to Jarvis")
  }
}
