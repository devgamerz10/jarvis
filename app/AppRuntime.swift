import AVFoundation
import Combine
import Foundation
import JarvisCore
import UIKit

/// The one set of long-lived objects, shared by the screens, the Action Button
/// intent and the "Hey Meta" start, so every start method reaches the same conversation.
@MainActor
final class AppRuntime {
  static let shared = AppRuntime()

  let store = ItemStore()
  let notifier = Notifier()
  let listener = Listener()
  let speaker = Speaker()
  let metaStart = MetaStart()
  let glassesButton = GlassesButton()
  let keeper = BackgroundKeeper()
  let wakeWord = WakeWord()
  private var prepWatch: Set<AnyCancellable> = []
  let conversation: Conversation
  let island: Island
  let clients = ClientStore()
  let money = MoneyStore()
  let ideas = IdeaStore()
  let cards = CardStore()
  let places = PlaceStore()
  let recaps = RecapStore()
  let capture = CaptureRequest()
  lazy var ask = AskEngine(items: store, clients: clients, cards: cards, recaps: recaps, money: money, ideas: ideas)

  private var syncTask: Task<Void, Never>?
  private var routeWatch: NSObjectProtocol?
  private var lifeWatch: [NSObjectProtocol] = []

  /// The switch is on and Jarvis is not on screen.
  var needsKeepAlive: Bool {
    glassesButton.isOn && UIApplication.shared.applicationState != .active
  }

  func keepAliveIfNeeded() {
    guard needsKeepAlive, conversation.phase == .idle, !recaps.isRecording else { return }
    keeper.start()
  }

  private init() {
    conversation = Conversation(store: store, notifier: notifier, listener: listener, speaker: speaker)
    island = Island(conversation: conversation, listener: listener)
    island.isRecordingMeeting = { [weak self] in self?.recaps.isRecording ?? false }
    island.meetingStartedAt = { [weak self] in self?.recaps.startedAt }
    // A meeting that stops while Jarvis listens or speaks leaves the audio session to them.
    recaps.mayCloseSession = { [weak self] in
      guard let self else { return true }
      return self.conversation.phase == .idle && !self.speaker.isBusy && !self.keeper.isRunning
    }
    notifier.store = store
    notifier.soundName = { [speaker] alert in speaker.alertFile(for: alert) }
    store.onChange = { [weak self] _ in self?.resync() }
    places.onChange = { [weak self] in self?.resync() }
    notifier.reserved = { [places] in places.groups.count + PrepScheduler.most }
    notifier.beforeSync = { [places] in await places.noteShown() }
    notifier.onClear = { [places] in places.disarm() }
    notifier.afterSync = { [weak self, places] in
      await places.schedule()
      await self?.schedulePrep()
    }
    // A new note or a saved meeting changes what the next briefing should say.
    clients.$notes.map { _ in () }.merge(with: clients.$clients.map { _ in () }, recaps.$recaps.map { _ in () })
      .dropFirst(3)
      .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
      .sink { [weak self] in Task { @MainActor in await self?.schedulePrep() } }
      .store(in: &prepWatch)
    notifier.onPlaceDone = { [places] group in places.finishGroup(group) }
    metaStart.onInvoked = { [weak self] in self?.conversation.start() }
    glassesButton.onPress = { [weak self] in self?.conversation.start() }
    glassesButton.begin()
    wakeWord.isFree = { [weak self] in self?.sessionIsFree ?? false }
    wakeWord.onHeard = { [weak self] in self?.conversation.start(cue: .wake) }
    wakeWord.begin()

    // A recap keeps transcribing between conversations: it lends the microphone
    // while Jarvis listens and takes it back afterwards.
    conversation.onStart = { [recaps, keeper] in
      keeper.stop()
      if recaps.isRecording { recaps.holdMicrophone() }
    }
    conversation.onEnd = { [weak self, recaps] in
      if recaps.isRecording { recaps.resumeMicrophone() }
      self?.keepAliveIfNeeded()
    }
    conversation.keepSession = { [weak self, recaps] in recaps.isRecording || (self?.needsKeepAlive ?? false) }
    // Locked phone: keep a silent stream so a glasses-button press can open the microphone.
    lifeWatch = [
      NotificationCenter.default.addObserver(
        forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
      ) { [weak self] _ in Task { @MainActor in self?.keepAliveIfNeeded() } },
      NotificationCenter.default.addObserver(
        forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
      ) { [weak self] _ in Task { @MainActor in self?.keeper.stop() } },
    ]
    listener.names = { [clients] in
      WordFixStore.shared.fixes.map(\.meant) + clients.clients.flatMap { [$0.name, $0.company ?? ""] }
    }
    conversation.route = { [weak self] text in await self?.route(text) }
    // Glasses connecting or dropping changes the audio route; keep the screens current.
    routeWatch = NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        // Touching the audio session while Jarvis speaks makes the voice break up.
        guard let self, self.sessionIsFree else { return }
        self.listener.refreshRoute()
      }
    }
    clients.upcomingTitles = { [store] client in
      let name = client.name.lowercased()
      return store.items
        .filter { $0.doneAt == nil && $0.due != nil && $0.title.lowercased().contains(name) }
        .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
        .map { $0.title }
    }
  }

  /// The other modules, tried in a fixed order. Each parser claims a sentence only
  /// when its own trigger words are there; nil hands it to the reminder flow.
  private func route(_ text: String) async -> String? {
    let now = Date()
    if let command = RecapCommand.parse(text) {
      let sentence = await recaps.handle(command, now: now)
      // Jarvis's own reply stays out of the transcript.
      if recaps.isRecording && conversation.phase != .idle { recaps.holdMicrophone() }
      return sentence
    }
    if let command = RescheduleCommand.parse(text) {
      let plan = command.plan(store.items, now: now, calendar: .current)
      store.move(plan.moved)
      return command.sentence(moved: plan.moved.count, repeating: plan.repeating)
    }
    if let command = CaptureCommand.parse(text) {
      capture.open(command)
      return CapturePhrases.opening(command)
    }
    if let command = PlaceCommand.parse(text) {
      return await places.handle(command, now: now)
    }
    if let idea = IdeaCommand.parse(text) {
      return ideas.handle(idea, now: now)
    }
    // A question about what is saved. Ahead of money, which would answer "how much did I
    // spend on travel" with the whole month; the client brief keeps its own wording.
    if Knowledge.isQuestion(text) {
      if let command = ClientCommand.parse(text), case .brief = command {
        conversation.changedNothing()
        return clients.handle(command, now: now)
      }
      if let answer = await ask.voiceAnswer(text) {
        conversation.changedNothing()
        return answer.sentence
      }
    }
    if let command = MoneyCommand.parse(text) {
      if let ask = money.question(for: command, now: now, gujarati: conversation.inGujarati) {
        guard await conversation.confirm(ask) else {
          conversation.changedNothing()
          return Confirmation.notSaved
        }
      } else {
        conversation.changedNothing()
      }
      return money.handle(command, now: now)
    }
    if let command = ReachCommand.parse(text) {
      conversation.changedNothing()
      return await Reach.handle(command, clients: clients.clients, cards: cards.cards, now: now) {
        [conversation] name, phone in
        await conversation.confirm(.call(name, phone: phone, gujarati: conversation.inGujarati))
      }
    }
    if let command = ClientCommand.parse(text) {
      return clients.handle(command, now: now)
    }
    return nil
  }

  /// A photo note becomes an ordinary note; the picture is kept beside the items file.
  func savePhotoNote(text: String, imageData: Data) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let item = Item(kind: .note, title: trimmed.isEmpty ? "Photo note" : trimmed, due: nil, createdAt: Date())
    store.apply(.save(item))
    let folder =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent("photos", isDirectory: true)
    guard let folder else { return }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try? imageData.write(to: folder.appendingPathComponent(item.id.uuidString + ".jpg"), options: .atomic)
  }

  /// The briefings for the coming meetings, as notifications a little before each.
  private func schedulePrep() async {
    await PrepScheduler.schedule(
      Prep.upcoming(
        store.items, clients: clients.clients, notes: clients.notes, recaps: recaps.recaps,
        now: Date(), calendar: .current))
  }

  /// Nobody is using the audio session: no conversation, no speech, no meeting being
  /// recorded and no keep-alive stream. Only then may its settings be touched.
  private var sessionIsFree: Bool {
    conversation.phase == .idle && !speaker.isBusy && !recaps.isRecording && !recaps.isStarting && !keeper.isRunning
      && !VoiceTeacher.isListening && !OnPhoneTest.isPlaying
  }

  /// Moves repeating items on, replaces every pending notification at once (with the
  /// spoken sounds already written, the default sound otherwise), then writes any
  /// missing spoken sounds and replaces the notifications again to use them.
  /// Called at launch, after every change, and when the app comes forward.
  func resync() {
    // Only on screen: the model is large, and a background launch has little memory.
    if UIApplication.shared.applicationState == .active { NeuralVoice.shared.prepare()
      GujaratiPack.shared.prepare()
      Brain.shared.resume() }
    // Not for a widget's tick in the background: it is slow, and the tick waits for it.
    if sessionIsFree, UIApplication.shared.applicationState == .active { listener.refreshRoute() }
    store.rollForward(now: Date())
    syncTask?.cancel()
    syncTask = Task { [store, notifier, speaker, conversation] in
      await notifier.refreshAllowed()
      if Task.isCancelled { return }
      // Always reached: no sound file stands between a change and its alerts.
      await notifier.sync(with: store.items)

      let planned = AlertPlan.pending(for: store.items, now: Date(), calendar: .current, limit: 64)
      var wroteAny = false
      for alert in planned.alerts {
        if Task.isCancelled { return }
        if speaker.alertFile(for: alert) != nil { continue }
        // Writing a sound file while a sentence plays makes the voice stutter.
        // The same goes for writing while he listens or is about to answer.
        while speaker.isBusy || conversation.phase != .idle {
          try? await Task.sleep(nanoseconds: 400_000_000)
          if Task.isCancelled { return }
        }
        // A file that cannot be written within its timeout keeps the default sound;
        // stop here rather than wait on every other one.
        guard await speaker.prepareAlertFile(for: alert) != nil else { break }
        wroteAny = true
      }
      if Task.isCancelled || !wroteAny { return }
      await notifier.sync(with: store.items)
    }
  }
}

/// What the camera sheet should open for; set by voice or by the More screen.
@MainActor
final class CaptureRequest: ObservableObject {
  @Published var mode: CaptureMode?
  /// Set to open the bill scanner, which belongs to Money.
  @Published var wantsBill = false

  func open(_ command: CaptureCommand) {
    switch command {
    case .card: mode = .card
    case .photoNote: mode = .photoNote
    case .bill: wantsBill = true
    }
  }
}
