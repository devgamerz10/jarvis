import Foundation

/// One JSON file in Application Support holding a list. Written atomically.
/// A file that will not decode is set aside as `<name>.corrupt-<timestamp>.json`, never overwritten.
struct JSONFile<Value: Codable> {
  let url: URL

  init(name: String) {
    let folder =
      FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    url = folder.appendingPathComponent(name + ".json")
  }

  func load() -> [Value] {
    guard let data = try? Data(contentsOf: url) else { return [] }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    if let values = try? decoder.decode([Value].self, from: data) { return values }
    let stamp = Int(Date().timeIntervalSince1970)
    let aside = url.deletingPathExtension().appendingPathExtension("corrupt-\(stamp).json")
    try? FileManager.default.moveItem(at: url, to: aside)
    return []
  }

  func save(_ values: [Value]) {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    guard let data = try? encoder.encode(values) else { return }
    try? data.write(to: url, options: .atomic)
  }
}
