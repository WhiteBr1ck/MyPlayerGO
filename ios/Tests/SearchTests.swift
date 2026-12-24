import XCTest
@testable import MyPlayerGO

final class SearchTests: XCTestCase {
    /// A number is asked for as the year first, then as a part of the title.
    func testNumbersAtTMDB() {
        func asks(_ q: String) -> [String] { SearchQuery(q).online.map { "\($0.text)|\($0.year)" } }
        XCTAssertEqual(asks("沙丘"), ["沙丘|0"])
        XCTAssertEqual(asks("沙丘 2021"), ["沙丘|2021", "沙丘 2021|0"])
        XCTAssertEqual(asks("1917"), ["1917|0"])
        XCTAssertEqual(asks("Wonder Woman 1984"), ["wonder woman|1984", "wonder woman 1984|0"])
        XCTAssertEqual(asks("  "), [])
    }
}
