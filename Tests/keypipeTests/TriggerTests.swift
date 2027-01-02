import XCTest

@testable import keypipe

final class TriggerTests: XCTestCase {
    func testDetectsCompletionAndResets() {
        var matcher = TriggerMatcher(triggers: ["@@@"])
        XCTAssertNil(matcher.feed("@"))
        XCTAssertNil(matcher.feed("@"))
        XCTAssertEqual(matcher.feed("@"), "@@@")
        XCTAssertEqual(matcher.buffer, "")
        XCTAssertNil(matcher.feed("@"))
        XCTAssertNil(matcher.feed("@"))
        XCTAssertEqual(matcher.feed("@"), "@@@")
    }

    func testNoMatchOnOtherInput() {
        var matcher = TriggerMatcher(triggers: ["@@@"])
        for ch in "hello @@" { XCTAssertNil(matcher.feed(ch)) }
    }

    func testBufferSlidesToKeepSuffix() {
        var matcher = TriggerMatcher(triggers: ["@@@"], maxBuffer: 4)
        for ch in "abcdef@@" { XCTAssertNil(matcher.feed(ch)) }
        XCTAssertEqual(matcher.buffer, "ef@@")
        XCTAssertEqual(matcher.feed("@"), "@@@")
    }

    func testDuplicateTriggersReturnTheString() {
        var matcher = TriggerMatcher(triggers: ["@@@", "@@@"])
        for ch in "@@" { XCTAssertNil(matcher.feed(ch)) }
        XCTAssertEqual(matcher.feed("@"), "@@@")
    }

    func testLongestMatchWinsInEitherOrder() {
        for triggers in [["ab", "aab"], ["aab", "ab"]] {
            var matcher = TriggerMatcher(triggers: triggers)
            var hit: String?
            for ch in "aab" { hit = matcher.feed(ch) }
            XCTAssertEqual(hit, "aab")
        }
    }
}
