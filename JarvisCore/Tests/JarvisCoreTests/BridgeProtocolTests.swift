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

  func testAudioMessages() {
    let start = fields(BridgeProtocol.audioStart(lang: "gu"))
    XCTAssertEqual(start["type"] as? String, "audio_start")
    XCTAssertEqual(start["rate"] as? Int, 16000)
    XCTAssertEqual(start["channels"] as? Int, 1)
    XCTAssertEqual(start["format"] as? String, "s16le")
    XCTAssertEqual(start["lang"] as? String, "gu")

    let chunk = fields(BridgeProtocol.audioChunk(seq: 3, Data([1, 0, 255, 127])))
    XCTAssertEqual(chunk["type"] as? String, "audio_chunk")
    XCTAssertEqual(chunk["seq"] as? Int, 3)
    XCTAssertEqual(Data(base64Encoded: chunk["b64"] as? String ?? ""), Data([1, 0, 255, 127]))

    let end = fields(BridgeProtocol.audioEnd(id: 9, enter: true))
    XCTAssertEqual(end["type"] as? String, "audio_end")
    XCTAssertEqual(end["id"] as? Int, 9)
    XCTAssertEqual(end["enter"] as? Bool, true)
  }

  func testTranscriptReply() {
    let raw = #"{"type":"transcript","ref":9,"status":"typed","lang":"gu","text":"આ ફાઇલ","seconds":0.4}"#
    let reply = BridgeReply.parse(raw)
    XCTAssertEqual(reply?.type, "transcript")
    XCTAssertEqual(reply?.status, "typed")
    XCTAssertEqual(reply?.text, "આ ફાઇલ")
    XCTAssertEqual(reply?.seconds, 0.4)
  }

  func testHelloReplyListsSpeechLanguages() {
    let reply = BridgeReply.parse(#"{"type":"ack","status":"ok","stt":["gu","hi","en"]}"#)
    XCTAssertEqual(reply?.stt, ["gu", "hi", "en"])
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
