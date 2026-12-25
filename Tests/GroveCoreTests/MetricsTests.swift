import XCTest
@testable import GroveCore

final class MetricsTests: XCTestCase {
    func testRatesAndLinkChanges() {
        let old = ["en0": Traffic(100, 800), "en1": Traffic(900, 20)]
        let new = ["en0": Traffic(2100, 30), "en1": Traffic(1500, 220), "en2": Traffic(90000, 999)]
        XCTAssertEqual(Traffic.rate(from: old, to: new, seconds: 2), Traffic(1300, 100))
        XCTAssertEqual(Traffic.rate(from: old, to: new, seconds: 60), Traffic())
        XCTAssertEqual(Traffic.rate(from: old, to: new, seconds: 0), Traffic())
    }

    func testDisplayLocaleDoesNotChangePortableRates() {
        XCTAssertEqual(Traffic.format(2500, locale: Locale(identifier: "de_DE")), "2,5K/s")
        XCTAssertEqual(Traffic.format(2500), "2.5K/s")
    }

    func testUnits() {
        XCTAssertEqual(Traffic.format(0), "0B/s")
        XCTAssertEqual(Traffic.format(2500), "2.5K/s")
        XCTAssertEqual(Traffic.format(12_000_000), "12M/s")
    }
}

extension MetricsTests {
    func testRoundingAndRateOverflow() {
        XCTAssertEqual(Traffic.format(999_999_999), "1.0G/s")
        XCTAssertEqual(Traffic.format(999_499), "999K/s")
        XCTAssertEqual(Traffic.rate(from: ["en0": Traffic()], to: ["en0": Traffic(.max, 0)], seconds: 0.5).received, .max)
    }
}
