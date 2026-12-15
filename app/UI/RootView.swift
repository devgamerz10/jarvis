// The whole app: three tabs (Today, Notes, Status), the bottom bar with the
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
  }

  @ViewBuilder
  private var currentTab: some View {
    switch tab {
    case .today:
      TodayScreen(store: store, listener: listener, speaker: speaker)
    case .notes:
      NotesScreen(store: store)
    case .status:
      StatusScreen(notifier: notifier, listener: listener, metaStart: metaStart)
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
  case today, notes, status
}

/// The floating glass bar: three tabs and the talk button.
private struct BottomBar: View {
  @Binding var tab: RootTab
  let onTalk: () -> Void

  var body: some View {
    HStack(spacing: Theme.Space.x4) {
      TabButton(title: "Today", tab: .today, selection: $tab)
      TabButton(title: "Notes", tab: .notes, selection: $tab)
      TabButton(title: "Status", tab: .status, selection: $tab)
      Spacer(minLength: Theme.Space.x8)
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

  private var selected: Bool { selection == tab }

  var body: some View {
    Button { selection = tab } label: {
      Text(title)
        .textRole(selected ? .tabSelected : .tab)
        .foregroundStyle(selected ? Theme.text : Theme.soft)
        .padding(.horizontal, Theme.Space.x16)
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
