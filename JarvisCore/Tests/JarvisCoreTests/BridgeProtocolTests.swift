import Foundation
import XCTest

@testable import JarvisCore

final class BridgeProtocolTests: XCTestCase {
  private func fields(_ json: String) -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
  }

  func testHelloCarriesTokenAndVersion() {
    let message = fields(BridgeProtocol.hello(token: "abc"))
    XCTAssertEqual(message["type"] as? String, "hello")
    XCTAssertEqual(message["token"] as? String, "abc")
    XCTAssertEqual(message["version"] as? Int, 1)
  }

  func testPair() {
    let message = fields(BridgeProtocol.pair(code: "123456"))
    XCTAssertEqual(message["type"] as? String, "pair")
    XCTAssertEqual(message["code"] as? String, "123456")
  }

  func testGujaratiTextSurvivesEncoding() {
    let text = "નમસ્તે, આ ફાઇલ ઠીક કર"
    let message = fields(BridgeProtocol.text(id: 7, text, lang: "gu"))
    XCTAssertEqual(message["text"] as? String, text)
    XCTAssertEqual(message["lang"] as? String, "gu")
    XCTAssertEqual(message["id"] as? Int, 7)
    XCTAssertEqual(message["enter"] as? Bool, false)
  }

  func testTextWithQuotesNewlinesAndEnter() {
    let text = "say \"hi\"\nline two \\ end"
    let message = fields(BridgeProtocol.text(id: 1, text, enter: true))
    XCTAssertEqual(message["text"] as? String, text)
    XCTAssertEqual(message["enter"] as? Bool, true)
    XCTAssertNil(message["lang"])
  }

  func testKeyAndCommand() {
    XCTAssertEqual(fields(BridgeProtocol.key(id: 2, "Esc"))["key"] as? String, "Esc")
    let command = fields(BridgeProtocol.command(id: 3, name: "haan", confidence: 0.82))
    XCTAssertEqual(command["name"] as? String, "haan")
    XCTAssertEqual(command["confidence"] as? Double, 0.82)
    XCTAssertNil(fields(BridgeProtocol.command(id: 4, name: "stop"))["confidence"])
  }

  func testParsesAck() {
    let reply = BridgeReply.parse(#"{"type":"ack","ref":12,"status":"typed"}"#)
    XCTAssertEqual(reply, BridgeReply(type: "ack", status: "typed", ref: 12, token: nil, t: nil))
  }

  func testParsesPairedAndPongAndIgnoresUnknownFields() {
    let paired = BridgeReply.parse(#"{"type":"paired","token":"tok","version":1,"future":[1,2]}"#)
    XCTAssertEqual(paired?.token, "tok")
    let pong = BridgeReply.parse(#"{"type":"pong","t":1234.5}"#)
    XCTAssertEqual(pong?.t, 1234.5)
  }

  func testAckWithNullRef() {
    let reply = BridgeReply.parse(#"{"type":"ack","ref":null,"status":"ok"}"#)
    XCTAssertEqual(reply?.status, "ok")
    XCTAssertNil(reply?.ref)
  }

  func testMalformedRepliesGiveNil() {
    for raw in ["", "{not json", "[1,2]", "\"text\"", #"{"status":"ok"}"#, #"{"type":5}"#] {
      XCTAssertNil(BridgeReply.parse(raw), raw)
    }
  }
}
