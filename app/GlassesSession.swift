import Foundation
import JarvisCore
import MWDATCore
import MWDATMockDevice
import MWDATMotion

/// Owns the link to the glasses: registration with the Meta AI app, the device
/// session, and the Motion stream with its sampling-rate fallback.
///
/// Everything the screen shows is a `@Published` property here.
@MainActor
final class GlassesSession: ObservableObject {
  /// Rates to try, fastest first. Motion's rate is fixed when it is attached,
  /// so falling back means removing Motion and attaching it again.
  static let fallbackRates: [(rate: MotionSamplingRate, hz: Int)] = [
    (.hz60, 60), (.hz30, 30), (.hz24, 24), (.hz15, 15), (.hz10, 10),
  ]

  // MARK: What the screen shows

  @Published var registration = "unknown"
  @Published var isRegistered = false
  @Published var sessionState = "no session"
  @Published var motionState = "not attached"
  @Published var requestedHz: Int?
  @Published var measuredHz = 0.0
  @Published var stableSeconds = 0.0
  @Published var sampleCount = 0
  @Published var accel: SIMD3<Double>?
  @Published var gyro: SIMD3<Double>?
  /// Orientation quaternion as (w, x, y, z).
  @Published var orientation: SIMD4<Double>?
  @Published var lastError: String?
  @Published var isConnected = false
  @Published var useMock = false
  /// True after the glasses refused a session because their own app is out of date.
  @Published var needsGlassesAppUpdate = false
  /// One line per pair of glasses the SDK knows about: name, link, fit to wear.
  @Published var deviceLines: [String] = []

  /// Called with every reading that has both acceleration and turn rate.
  var onReading: ((MotionReading) -> Void)?

  // MARK: Private state

  private var session: DeviceSession?
  private var motion: Motion?
  private var rateIndex = 0
  private var meter = RateMeter()

  /// Tasks tied to the current device session.
  private var sessionTasks: [Task<Void, Never>] = []
  /// Task and listener tokens tied to the current Motion capability.
  private var sampleTask: Task<Void, Never>?
  private var motionTokens: [Any] = []
  private var registrationTask: Task<Void, Never>?
  private var devicesTask: Task<Void, Never>?
  private var deviceTokens: [Any] = []
  private var deviceInfo: [String: String] = [:]
  /// Waits for glasses to become reachable before a session is made.
  private var connectTask: Task<Void, Never>?

  // MARK: Setup and registration

  /// Call once at app launch, after `Wearables.configure()`.
  func begin() {
    guard registrationTask == nil else { return }
    registrationTask = Task { [weak self] in
      for await state in Wearables.shared.registrationStateStream() {
        guard let self else { return }
        switch state {
        case .registered: self.registration = "registered"
        case .registering: self.registration = "registering"
        case .available: self.registration = "not registered"
        case .unavailable: self.registration = "not registered, no glasses"
        default: self.registration = String(describing: state)
        }
        if case .registered = state { self.isRegistered = true } else { self.isRegistered = false }
      }
    }
    devicesTask = Task { [weak self] in
      for await identifiers in Wearables.shared.devicesStream() {
        self?.devicesChanged(identifiers)
      }
    }
  }

  /// Rebuilds the list of known glasses and listens to each one's state.
  private func devicesChanged(_ identifiers: [DeviceIdentifier]) {
    deviceTokens = []
    deviceInfo = [:]
    for identifier in identifiers {
      guard let device = Wearables.shared.deviceForIdentifier(identifier) else { continue }
      let name = device.nameOrId()
      deviceInfo[name] = "state not reported yet"
      deviceTokens.append(
        device.addDeviceStateListener { [weak self] state in
          let line =
            "link \(state.linkState) · \(state.compatibility) · \(state.donState) · "
            + "battery \(state.batteryLevel.map { "\($0)%" } ?? "unknown")"
          Task { @MainActor in
            self?.deviceInfo[name] = line
            self?.publishDevices()
          }
        })
    }
    publishDevices()
  }

  private func publishDevices() {
    deviceLines = deviceInfo.keys.sorted().map { "\($0): \(deviceInfo[$0] ?? "")" }
  }

  /// Opens the Meta AI app so the user can approve Jarvis.
  func register() {
    Task {
      do {
        try await Wearables.shared.startRegistration()
      } catch {
        lastError = "Registration: \(error.localizedDescription)"
      }
    }
  }

  /// Meta AI calls the app back through its URL scheme after approval.
  func handle(url: URL) {
    guard
      let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      components.queryItems?.contains(where: { $0.name == "metaWearablesAction" }) == true
    else { return }
    Task {
      do {
        _ = try await Wearables.shared.handleUrl(url)
      } catch {
        lastError = "Callback: \(error.localizedDescription)"
      }
    }
  }

  /// Opens the page in Meta AI that updates the app on the glasses.
  func openGlassesAppUpdate() {
    Task {
      do {
        try await Wearables.shared.openDATGlassesAppUpdate()
        needsGlassesAppUpdate = false
      } catch {
        lastError = "Could not open Meta AI: \(error.localizedDescription)"
      }
    }
  }

  // MARK: Session

  /// Starts a session. If no glasses are reachable yet, waits up to 30 seconds
  /// for them, because the device list fills in a moment after launch.
  func connect() {
    disconnect()
    lastError = nil
    rateIndex = 0
    isConnected = true
    sessionState = "looking for glasses"
    let selector = AutoDeviceSelector(wearables: Wearables.shared)
    connectTask = Task { [weak self] in
      let found = await Self.waitForDevice(selector, seconds: 30)
      guard !Task.isCancelled, let self else { return }
      if found {
        self.startSession(selector)
      } else {
        self.disconnect()
        self.lastError =
          "No glasses reachable after 30 s. Check the Glasses found list above: "
          + "it must show your glasses with a connected link."
      }
    }
  }

  private static func waitForDevice(_ selector: AutoDeviceSelector, seconds: Double) async -> Bool {
    if selector.activeDevice != nil { return true }
    return await withTaskGroup(of: Bool.self) { group in
      group.addTask {
        for await device in selector.activeDeviceStream() where device != nil { return true }
        return false
      }
      group.addTask {
        try? await Task.sleep(for: .seconds(seconds))
        return false
      }
      let first = await group.next() ?? false
      group.cancelAll()
      return first
    }
  }

  private func startSession(_ selector: AutoDeviceSelector) {
    do {
      let session = try Wearables.shared.createSession(deviceSelector: selector)
      self.session = session

      // Subscribe before start() so the first state change is not missed.
      let states = session.stateStream()
      let errors = session.errorStream()
      sessionTasks = [
        Task { [weak self] in
          for await state in states { self?.sessionChanged(to: state) }
        },
        Task { [weak self] in
          for await error in errors {
            self?.lastError = "Session: \(error.description)"
            if case .datAppOnTheGlassesUpdateRequired = error { self?.needsGlassesAppUpdate = true }
          }
        },
      ]
      try session.start()
    } catch {
      disconnect()
      lastError = "Connect: \(error.localizedDescription)"
    }
  }

  func disconnect() {
    connectTask?.cancel()
    connectTask = nil
    detachMotion()
    sessionTasks.forEach { $0.cancel() }
    sessionTasks = []
    session?.stop()
    session = nil
    isConnected = false
    sessionState = "no session"
  }

  private func sessionChanged(to state: DeviceSessionState) {
    sessionState = String(describing: state)
    switch state {
    case .started:
      // Also reached after a pause; attach only if Motion is not there yet.
      if motion == nil { attachMotion() }
    case .stopped:
      // Terminal. The user taps Connect to make a new session.
      detachMotion()
      sessionTasks.forEach { $0.cancel() }
      sessionTasks = []
      session = nil
      isConnected = false
    default:
      break
    }
  }

  // MARK: Motion

  private func attachMotion() {
    guard let session else { return }
    let choice = Self.fallbackRates[rateIndex]
    requestedHz = choice.hz
    meter.reset()
    publishMeter()

    do {
      guard
        let motion = try session.addMotion(
          configuration: MotionConfiguration(samplingRate: choice.rate)
        )
      else {
        motionState = "these glasses report no motion sensors"
        return
      }
      self.motion = motion

      // One reader only: the stream has room for a single consumer.
      let samples = motion.samples
      sampleTask = Task { [weak self] in
        for await sample in samples {
          self?.received(sample)
        }
      }
      motionTokens = [
        motion.statePublisher.listen { [weak self] state in
          Task { @MainActor in self?.motionState = String(describing: state) }
        },
        motion.errorPublisher.listen { [weak self] error in
          Task { @MainActor in self?.motionFailed(error) }
        },
      ]
      motionState = String(describing: motion.state)
      motion.start()
    } catch {
      lastError = "Motion would not attach: \(error.localizedDescription)"
    }
  }

  private func detachMotion() {
    sampleTask?.cancel()
    sampleTask = nil
    motionTokens = []
    if motion != nil {
      motion?.stop()
      try? session?.removeMotion()
    }
    motion = nil
    motionState = "not attached"
  }

  private func motionFailed(_ error: MotionError) {
    switch error {
    case .sensorUnavailable:
      // The glasses could not run the sensors at this rate. Try the next one.
      let failedHz = Self.fallbackRates[rateIndex].hz
      detachMotion()
      if rateIndex + 1 < Self.fallbackRates.count {
        rateIndex += 1
        lastError = "\(failedHz) Hz unavailable, trying \(Self.fallbackRates[rateIndex].hz) Hz"
        attachMotion()
      } else {
        lastError = "Motion sensor unavailable at every rate (60, 30, 24, 15, 10 Hz)"
      }
    default:
      lastError = "Motion: \(error.description)"
    }
  }

  private func received(_ sample: MWDATMotion.MotionSample) {
    meter.add(timestampNs: Int64(sample.timestampNs))
    publishMeter()
    if let a = sample.accelerometer, let g = sample.gyroscope {
      onReading?(
        MotionReading(
          t: Double(sample.timestampNs) / 1e9,
          ax: Double(a.x), ay: Double(a.y), az: Double(a.z),
          gx: Double(g.x), gy: Double(g.y), gz: Double(g.z)))
    }
    // Each reading can be missing on its own, so update only what arrived.
    if let a = sample.accelerometer {
      accel = SIMD3(Double(a.x), Double(a.y), Double(a.z))
    }
    if let g = sample.gyroscope {
      gyro = SIMD3(Double(g.x), Double(g.y), Double(g.z))
    }
    if let q = sample.orientation {
      orientation = SIMD4(Double(q.w), Double(q.x), Double(q.y), Double(q.z))
    }
  }

  private func publishMeter() {
    measuredHz = meter.rateHz
    stableSeconds = meter.stableSeconds
    sampleCount = meter.sampleCount
  }

  // MARK: Mock glasses

  /// Switches between real glasses and Meta's simulated pair.
  func setMock(_ enabled: Bool) {
    disconnect()
    useMock = enabled
    if enabled {
      do {
        MockDeviceKit.shared.enable()
        let glasses = try MockDeviceKit.shared.pairGlasses(model: .rayBanMeta)
        glasses.services.motion.setMotionFeed(fileURL: try Self.writeMockFeed())
        glasses.powerOn()
        glasses.unfold()
        glasses.don()
      } catch {
        lastError = "Mock glasses: \(error.localizedDescription)"
      }
    } else {
      Task { await MockDeviceKit.shared.disable() }
    }
  }

  /// Writes a synthetic recording: gravity on z plus a slow 1 Hz nod.
  /// Format is fixed by the SDK: 14 columns, no header:
  /// timestampNs, accel xyz, gyro xyz, mag xyz, orientation w x y z.
  private static func writeMockFeed() throws -> URL {
    var rows: [String] = []
    for i in 0..<3600 {
      let t = Double(i) / 60.0
      let wave = sin(2 * Double.pi * t)
      let ns = Int64(t * 1e9)
      rows.append(
        String(
          format: "%lld,%.4f,0,9.8067,0,%.4f,0,20,0,40,1,0,0,0",
          ns, 0.5 * wave, 0.2 * wave))
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("mock-motion.csv")
    try rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    return url
  }
}
