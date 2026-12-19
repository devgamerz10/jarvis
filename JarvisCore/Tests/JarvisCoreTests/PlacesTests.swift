import XCTest
@testable import JarvisCore

final class PlacesTests: XCTestCase {
    func testRemindWhenReaching() {
        XCTAssertEqual(
            PlaceCommand.parse("Remind me to collect the samples when I reach the factory."),
            .remind(title: "collect the samples", place: "factory", onArrive: true))
        XCTAssertEqual(
            PlaceCommand.parse("When I get to Rao\u{2019}s office remind me to ask about the payment"),
            .remind(title: "ask about the payment", place: "rao's office", onArrive: true))
    }

    func testRemindWhenLeaving() {
        XCTAssertEqual(
            PlaceCommand.parse("remind me to call Mehta when I leave home"),
            .remind(title: "call Mehta", place: "home", onArrive: false))
    }

    func testSaveThisPlace() {
        XCTAssertEqual(PlaceCommand.parse("Save this place as the factory"), .savePlace(name: "factory"))
        XCTAssertEqual(PlaceCommand.parse("This location is home"), .savePlace(name: "home"))
    }

    func testTimedRemindersAreLeftAlone() {
        XCTAssertNil(PlaceCommand.parse("remind me to call Rao at 5 pm"))
        XCTAssertNil(PlaceCommand.parse("remind me to send the invoice in two hours"))
        XCTAssertNil(PlaceCommand.parse("what is on today"))
    }

    func testFindingAPlace() {
        let factory = Place(name: "Factory", latitude: 21.17, longitude: 72.83)
        let office = Place(name: "Ring Road office", latitude: 21.19, longitude: 72.82)
        XCTAssertEqual(PlaceRules.find("the factory", in: [factory, office]), factory)
        XCTAssertEqual(PlaceRules.find("office", in: [factory, office]), office)
        XCTAssertNil(PlaceRules.find("godown", in: [factory, office]))
    }

    func testAlertText() {
        XCTAssertEqual(
            PlaceRules.alertText(titles: ["Collect the samples", "Meet Rao"], place: "Factory", onArrive: true),
            "You are at Factory: Collect the samples; Meet Rao.")
    }
}
