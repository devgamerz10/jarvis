import XCTest
@testable import JarvisCore

final class ReachTests: XCTestCase {
    func testCallMessageAndWhatsApp() {
        XCTAssertEqual(ReachCommand.parse("Call Rao"), .reach(way: .call, name: "rao"))
        XCTAssertEqual(ReachCommand.parse("Jarvis, phone Kiran Shah please."), .reach(way: .call, name: "kiran shah"))
        XCTAssertEqual(ReachCommand.parse("WhatsApp Mehta"), .reach(way: .whatsapp, name: "mehta"))
        XCTAssertEqual(ReachCommand.parse("send a whats app to Amisha Consultancy"), .reach(way: .whatsapp, name: "amisha consultancy"))
        XCTAssertEqual(ReachCommand.parse("send a message to Dharmesh"), .reach(way: .message, name: "dharmesh"))
    }

    func testRemindersAndLongerSentencesAreLeftAlone() {
        XCTAssertNil(ReachCommand.parse("call Rao at 5 pm"))
        XCTAssertNil(ReachCommand.parse("call Rao tomorrow"))
        XCTAssertNil(ReachCommand.parse("remind me to call Rao"))
        XCTAssertNil(ReachCommand.parse("message Rao about the payment"))
        XCTAssertNil(ReachCommand.parse("call me back"))
        XCTAssertNil(ReachCommand.parse("call Rao next week"))
        XCTAssertNil(ReachCommand.parse("text Rao the address"))
        XCTAssertNil(ReachCommand.parse("call the bank"))
        XCTAssertNil(ReachCommand.parse("call my lawyer"))
        XCTAssertNil(ReachCommand.parse("call the client when I reach the office"))
    }

    func testNumbers() {
        XCTAssertEqual(ReachRules.link(.call, phone: "+91 99252 33666"), "tel:+919925233666")
        XCTAssertEqual(ReachRules.link(.message, phone: "99252-33666"), "sms:9925233666")
        XCTAssertEqual(ReachRules.link(.whatsapp, phone: "9925233666"), "https://wa.me/919925233666")
        XCTAssertEqual(ReachRules.link(.whatsapp, phone: "099252 33666"), "https://wa.me/919925233666")
        XCTAssertEqual(ReachRules.link(.whatsapp, phone: "+971 50 123 4567"), "https://wa.me/971501234567")
        XCTAssertNil(ReachRules.link(.call, phone: "12"))
        XCTAssertNil(ReachRules.link(.whatsapp, phone: "234567"))
    }
}
