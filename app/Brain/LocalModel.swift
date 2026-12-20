// Qwen3 4B, run on the iPhone by llama.cpp. It is loaded for one job and released
// straight after: it needs more memory than everything else in Jarvis together.

import Foundation
import llama

/// One loaded model. Used from a single queue, see `Brain`.
final class LocalModel {
  private let model: OpaquePointer
  private let context: OpaquePointer
  private let vocabulary: OpaquePointer
  private static let contextSize: UInt32 = 4096
  private static let batchSize = 512
  private static let started: Void = llama_backend_init()

  init?(path: String) {
    _ = Self.started
    var modelSettings = llama_model_default_params()
    modelSettings.n_gpu_layers = 99
    guard let model = llama_model_load_from_file(path, modelSettings) else { return nil }
    var settings = llama_context_default_params()
    settings.n_ctx = Self.contextSize
    settings.n_batch = UInt32(Self.batchSize)
    settings.n_threads = 4
    settings.n_threads_batch = 4
    guard let context = llama_init_from_model(model, settings), let vocabulary = llama_model_get_vocab(model) else {
      llama_model_free(model)
      return nil
    }
    self.model = model
    self.context = context
    self.vocabulary = vocabulary
  }

  deinit {
    llama_free(context)
    llama_model_free(model)
  }

  /// The model's answer, or nil when the prompt does not fit, the phone refuses the
  /// work (Jarvis left the screen), or `shouldStop` says so.
  func answer(_ prompt: String, longest: Int, shouldStop: () -> Bool) -> String? {
    let bytes = Int32(prompt.utf8.count)
    var tokens = [llama_token](repeating: 0, count: Int(bytes) + 8)
    let count = Int(llama_tokenize(vocabulary, prompt, bytes, &tokens, Int32(tokens.count), false, true))
    guard count > 0, count + longest <= Int(Self.contextSize) else { return nil }

    llama_memory_clear(llama_get_memory(context), true)
    guard let batch = llama_batch_ext_init(context) else { return nil }
    defer { llama_batch_ext_free(batch) }
    // Always the likeliest word: notes should be the same each time, not inventive.
    guard let sampler = llama_sampler_init_greedy() else { return nil }
    defer { llama_sampler_free(sampler) }

    var position = 0
    while position < count {
      if shouldStop() { return nil }
      llama_batch_ext_clear(batch)
      let end = min(position + Self.batchSize, count)
      for index in position..<end {
        guard add(tokens[index], at: index, to: batch, wantsAnswer: index == count - 1) else { return nil }
      }
      guard llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0 else { return nil }
      position = end
    }

    // Letters can be split between tokens, so the bytes are joined before reading them.
    var written: [UInt8] = []
    for _ in 0..<longest {
      if shouldStop() { return nil }
      let token = llama_sampler_sample(sampler, context, -1)
      if llama_vocab_is_eog(vocabulary, token) { break }
      var piece = [CChar](repeating: 0, count: 256)
      let length = llama_token_to_piece(vocabulary, token, &piece, Int32(piece.count), 0, false)
      if length > 0 { written += piece[0..<Int(length)].map { UInt8(bitPattern: $0) } }
      llama_batch_ext_clear(batch)
      guard add(token, at: position, to: batch, wantsAnswer: true),
        llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch) == 0
      else { return nil }
      position += 1
    }
    return String(decoding: written, as: UTF8.self)
  }

  private func add(_ token: llama_token, at position: Int, to batch: OpaquePointer, wantsAnswer: Bool) -> Bool {
    let index = llama_batch_ext_add_token(batch, 0, token)
    guard index >= 0 else { return false }
    var place = llama_pos(position)
    return llama_batch_ext_set_pos(batch, index, &place)
      && llama_batch_ext_set_output_logits(batch, index, wantsAnswer)
  }
}
