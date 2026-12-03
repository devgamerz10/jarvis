import Foundation

/// The JSON messages the phone and the Windows helper exchange (protocol
/// version 1). Building and parsing live here so they can be tested without a
/// network. Unknown fields in replies are ignored.
public enum BridgeProtocol {
  public static let version = 1

  public static func hello(token: String) -> String {
    encode(["type": "hello", "token": token, "device": "phone", "version": version])
  }

  public static func pair(code: String) -> String {
    encode(["type": "pair", "code": code, "device": "phone", "version": version])
  }

  /// `lang` is a hint such as "gu" or "en". `enter` presses Enter after the text.
  public static func text(id: Int, _ text: String, lang: String? = nil, enter: Bool = false) -> String {
    var message: [String: Any] = ["type": "text", "id": id, "text": text, "enter": enter]
    if let lang { message["lang"] = lang }
    return encode(message)
  }

  public static func key(id: Int, _ key: String) -> String {
    encode(["type": "key", "id": id, "key": key])
  }

  public static func command(id: Int, name: String, confidence: Double? = nil) -> String {
    var message: [String: Any] = ["type": "command", "id": id, "name": name]
    if let confidence { message["confidence"] = confidence }
    return encode(message)
  }

  /// `t` comes back unchanged in the pong, so the sender can time the round trip.
  public static func ping(t: Double) -> String {
    encode(["type": "ping", "t": t])
  }

  private static func encode(_ message: [String: Any]) -> String {
    let data = (try? JSONSerialization.data(withJSONObject: message, options: [.sortedKeys])) ?? Data()
    return String(decoding: data, as: UTF8.self)
  }
}

/// A message from the helper.
public struct BridgeReply: Equatable {
  /// "ack", "paired" or "pong".
  public var type: String
  /// For acks: "ok", "typed", "paused", "blocked", "bad_token", "bad_code", ...
  public var status: String?
  /// The `id` of the message this ack answers.
  public var ref: Int?
  /// Sent once, in reply to a correct pairing code.
  public var token: String?
  /// Echo of the ping time.
  public var t: Double?

  /// Returns nil for anything that is not a JSON object with a string "type".
  public static func parse(_ raw: String) -> BridgeReply? {
    guard
      let object = try? JSONSerialization.jsonObject(with: Data(raw.utf8)),
      let fields = object as? [String: Any],
      let type = fields["type"] as? String
    else { return nil }
    return BridgeReply(
      type: type,
      status: fields["status"] as? String,
      ref: (fields["ref"] as? NSNumber)?.intValue,
      token: fields["token"] as? String,
      t: (fields["t"] as? NSNumber)?.doubleValue)
  }
}
