import XCTest

@testable import JarvisCore

final class SmokeTests: XCTestCase {
  func testPackageBuilds() {
    XCTAssertEqual(JarvisCore.name, "JarvisCore")
  }
}
