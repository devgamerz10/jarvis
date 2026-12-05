import JarvisCore
import SwiftUI

/// Silent mode experiment: record examples of each word said normally,
/// whispered and mouthed, then measure whether head motion tells them apart.
struct SilentScreen: View {
  @ObservedObject var store: SilentStore
  @ObservedObject var glasses: GlassesSession
  @ObservedObject var bridge: Bridge
  @AppStorage("silent.condition") private var condition = "silent"
  @AppStorage("silent.word") private var word = SilentStore.words[0]
  @AppStorage("silent.testing") private var testing = false
  @AppStorage("silent.accel") private var useAccel = true
  @AppStorage("silent.gyro") private var useGyro = true
  @AppStorage("silent.orientation") private var useOrientation = true
  @State private var confirmDelete = false

  private var features: FeatureSet {
    var set: FeatureSet = []
    if useAccel { set.insert(.accel) }
    if useGyro { set.insert(.gyro) }
    if useOrientation { set.insert(.orientation) }
    return set
  }

  private var motionReady: Bool { glasses.isConnected && glasses.measuredHz > 1 }

  var body: some View {
    NavigationStack {
      List {
        Section {
          Picker("How you say it", selection: $condition) {
            ForEach(SilentStore.conditions, id: \.0) { code, name in Text(name).tag(code) }
          }
          .pickerStyle(.segmented)
          Picker("Mode", selection: $testing) {
            Text("Record examples").tag(false)
            Text("Test a word").tag(true)
          }
          .pickerStyle(.segmented)
        } footer: {
          Text(
            motionReady
              ? "Keep your head still. Hold the button, say the word once, let go."
              : "Motion data is not arriving. Tap Connect on the Glasses tab first.")
        }

        if !testing {
          Section("Word") {
            ForEach(SilentStore.words, id: \.self) { item in
              Button {
                word = item
              } label: {
                HStack {
                  Image(systemName: word == item ? "largecircle.fill.circle" : "circle")
                  Text(item).foregroundStyle(.primary)
                  Spacer()
                  let count = store.count(word: item, condition: condition)
                  Text("\(count) of \(SilentStore.target)")
                    .monospacedDigit()
                    .foregroundStyle(count >= SilentStore.target ? .green : .secondary)
                }
              }
            }
          }
        }

        Section {
          holdButton
          HStack {
            Text("Result")
            Spacer()
            Text(store.message).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
          }
        }

        Section {
          Toggle("Acceleration", isOn: $useAccel)
          Toggle("Turn rate (gyro)", isOn: $useGyro)
          Toggle("Angle turned", isOn: $useOrientation)
          Button(store.isEvaluating ? "Working…" : "Evaluate") {
            store.evaluate(condition: condition, set: features)
          }
          .disabled(store.isEvaluating || features.isEmpty)
          if let result = store.result {
            resultRows(result)
          }
        } header: {
          Text("Does it work?")
        } footer: {
          Text(
            "Each example is guessed using all the others. Accuracy must be well above "
              + "chance, and the luck figure below 5%, before the signal counts as real.")
        }

        Section("Examples") {
          Button("Delete the last example") { store.deleteLast(condition: condition) }
          Button("Delete all \(conditionName) examples", role: .destructive) { confirmDelete = true }
          Button("Send all examples to the laptop") {
            for recording in store.recordings { bridge.sendRecording(recording) }
            store.message = "Sent \(store.recordings.count) to the laptop"
          }
          .disabled(!bridge.isConnected || store.recordings.isEmpty)
        }
      }
      .navigationTitle("Silent")
      .confirmationDialog("Delete all \(conditionName) examples?", isPresented: $confirmDelete) {
        Button("Delete", role: .destructive) { store.deleteAll(condition: condition) }
      }
    }
  }

  private var conditionName: String {
    SilentStore.conditions.first { $0.0 == condition }?.1.lowercased() ?? condition
  }

  /// Records for as long as a finger rests on it.
  private var holdButton: some View {
    HStack {
      Image(systemName: store.isCapturing ? "waveform.circle.fill" : "hand.tap.fill")
        .font(.system(size: 40))
      VStack(alignment: .leading) {
        Text(store.isCapturing ? "Recording…" : (testing ? "Hold and say any word" : "Hold and say: \(word)"))
          .font(.title3.weight(.semibold))
        Text("Let go when the word is finished").font(.footnote).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 14)
    .foregroundStyle(store.isCapturing ? Color.red : Color.accentColor)
    .contentShape(Rectangle())
    .opacity(motionReady ? 1 : 0.4)
    .gesture(
      DragGesture(minimumDistance: 0)
        .onChanged { _ in
          if motionReady && !store.isCapturing { store.begin() }
        }
        .onEnded { _ in
          guard store.isCapturing else { return }
          if testing {
            store.endAndGuess(condition: condition, set: features)
          } else {
            store.endAndSave(word: word, condition: condition)
          }
        })
  }

  @ViewBuilder
  private func resultRows(_ result: Evaluation) -> some View {
    let real = result.pValue < 0.05 && result.accuracy > result.chance
    row("Examples", "\(result.count)")
    row("Accuracy", String(format: "%.0f%%", result.accuracy * 100))
    row("Chance", String(format: "%.0f%%", result.chance * 100))
    row("Could be luck", String(format: "%.1f%%", result.pValue * 100))
    HStack {
      Text("Verdict")
      Spacer()
      Text(real ? "Real signal" : "No signal found").foregroundStyle(real ? .green : .red)
    }
    VStack(alignment: .leading, spacing: 4) {
      Text("Said (rows) and guessed (columns)").font(.footnote).foregroundStyle(.secondary)
      Grid(horizontalSpacing: 10, verticalSpacing: 4) {
        GridRow {
          Text("")
          ForEach(result.words, id: \.self) { Text($0.prefix(4)).font(.caption2) }
        }
        ForEach(Array(result.words.enumerated()), id: \.offset) { index, name in
          GridRow {
            Text(name).font(.caption).gridColumnAlignment(.leading)
            ForEach(Array(result.confusion[index].enumerated()), id: \.offset) { column, count in
              Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(column == index ? Color.green : (count > 0 ? Color.red : Color.secondary))
            }
          }
        }
      }
    }
  }

  private func row(_ title: String, _ value: String) -> some View {
    HStack {
      Text(title)
      Spacer()
      Text(value).monospacedDigit().foregroundStyle(.secondary)
    }
  }
}
