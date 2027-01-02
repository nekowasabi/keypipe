import XCTest

@testable import keypipe

/// Bounded-exhaustive check of the @@@ firing contract against the real
/// TriggerMatcher and Engine. See .claude/skills/verify-keypipe-trigger/SKILL.md.
final class TriggerExhaustiveTests: XCTestCase {
    private let alphabet: [Character] = ["@", "a", "\n", "\u{0301}"]
    private let maxLength = 8
    private let trigger = "@@@"

    private func forEachInput(_ body: ([Character]) -> Bool) {
        var stack: [[Character]] = [[]]
        while let input = stack.popLast() {
            guard body(input) else { return }
            if input.count < maxLength {
                for ch in alphabet { stack.append(input + [ch]) }
            }
        }
    }

    private func actualFires(_ input: [Character], maxBuffer: Int) -> [Int] {
        var matcher = TriggerMatcher(triggers: [trigger], maxBuffer: maxBuffer)
        return input.indices.filter { matcher.feed(input[$0]) != nil }
    }

    /// Spec: the action fires on the keystroke that completes three @ in a
    /// row since the last fire. Any other keystroke breaks the run.
    private func expectedFires(_ input: [Character]) -> [Int] {
        var run = 0
        var fires: [Int] = []
        for (i, ch) in input.enumerated() {
            run = ch == "@" ? run + 1 : 0
            if run == 3 {
                fires.append(i)
                run = 0
            }
        }
        return fires
    }

    private func describe(_ input: [Character]) -> String {
        input.map { $0 == "\n" ? "\\n" : $0 == "\u{0301}" ? "U+0301" : String($0) }
            .joined(separator: " ")
    }

    func testEveryInputFiresOncePerAtAtAtWithReset() {
        for maxBuffer in [3, 4] {
            forEachInput { input in
                let actual = actualFires(input, maxBuffer: maxBuffer)
                let expected = expectedFires(input)
                if actual != expected {
                    XCTFail(
                        "maxBuffer \(maxBuffer), keys [\(describe(input))]: fired at \(actual), want \(expected)"
                    )
                    return false
                }
                return true
            }
        }
    }

    /// The default buffer, through Engine.key as the daemon and --smoke-feed drive it.
    func testEngineFiresOncePerAtAtAt() {
        let config = KeypipeConfig(rules: [Rule(trigger: .text(trigger))], hud: false)
        let desktop = FakeDesktop()
        forEachInput { input in
            var engine = Engine(
                config: config, desktop: desktop,
                shell: { _, _, _, _ in .exited(0, stdout: "") }, emit: { _ in })
            var actual: [Int] = []
            for (i, ch) in input.enumerated() {
                engine.key(ch)
                if engine.hits > actual.count { actual.append(i) }
            }
            let expected = expectedFires(input)
            if actual != expected {
                XCTFail("keys [\(describe(input))]: fired at \(actual), want \(expected)")
                return false
            }
            return true
        }
    }

    func testAtAtAtFiresAfterAnyPrefixUpToThreeBuffers() {
        for length in 0...(3 * triggerMaxBuffer) {
            let prefix = (0..<length).map { alphabet[$0 % alphabet.count] }
            let input = prefix + ["a", "@", "@", "@"]
            let actual = actualFires(input, maxBuffer: triggerMaxBuffer)
            let expected = expectedFires(input)
            XCTAssertEqual(actual, expected, "prefix length \(length)")
            XCTAssertEqual(
                actual.last, input.count - 1, "prefix length \(length): final @@@ must fire")
        }
    }
}
