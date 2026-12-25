import XCTest
@testable import MachariSuite
final class SuiteTests:XCTestCase {
    func testCorpus() {
        let c = Corpus.shared
        XCTAssertEqual(c.chapters.count,114)
        XCTAssertEqual(c.chapters.flatMap(\.lines).count,6236)
        XCTAssertTrue(c.fontReady)
    }
}
