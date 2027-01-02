import XCTest

@testable import keypipe

/// The rule Engine.fire picks among `candidates`. A hotkey, because only hotkeys reach rule
/// selection in a terminal.
private func fired(_ candidates: [Rule], _ snapshot: Snapshot) -> Rule? {
    let hotkey = Hotkey(modifiers: [.ctrl], key: "k")
    let rules = candidates.map { rule -> Rule in
        var rule = rule
        rule.trigger = .hotkey(hotkey)
        return rule
    }
    var engine = Engine(
        config: KeypipeConfig(rules: rules),
        desktop: FakeDesktop(app: snapshot.app, focus: snapshot.focus),
        shell: { _, _, _, _ in .exited(0, stdout: "") }, emit: { _ in })
    if case .delivered(let index, _) = engine.fire(.hotkey(hotkey)) { return candidates[index] }
    return nil
}

final class ContextTests: XCTestCase {
    func testFocusAndAppSelection() {
        let any = Rule(trigger: "@@@")
        let app = Rule(trigger: "@@@", when: When(app: ["terminal"]))
        let text = Rule(trigger: "@@@", when: When(focus: .textField))
        XCTAssertEqual(fired([app, text, any], Snapshot(app: "editor", focus: .text)), text)
        XCTAssertEqual(fired([app, text, any], Snapshot(app: "terminal", focus: .nothing)), app)
        XCTAssertEqual(fired([app, text, any], Snapshot(focus: .nothing)), any)
        XCTAssertNil(fired([app, text], Snapshot(focus: .nothing)))
        XCTAssertNil(fired([any], Snapshot(focus: .composing)))
        XCTAssertNil(
            fired([text], Snapshot(app: "terminal", focus: .terminal)),
            "a terminal pane is never a field")
        XCTAssertEqual(
            fired([text, app, any], Snapshot(app: "terminal", focus: .terminal)), app,
            "a rule that reads no field is judged by its conditions")
    }

    func testFirstSatisfiedRuleWins() {
        let first = Rule(trigger: "@@@", output: Guarded(primary: .builtin(.notify)))
        let second = Rule(trigger: "@@@")
        XCTAssertEqual(fired([first, second], Snapshot(focus: .text)), first)
    }
}

final class FakeDesktopContextTests: XCTestCase {
    func testOwnsPtyIsTerminalFocusWithoutAField() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try
            #"{"app":"com.example.someterm","ownsPty":true,"focusIsTextField":true,"fieldText":"pane"}"#
            .write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(
            try FakeDesktop(path: url.path).snapshot(),
            Snapshot(app: "com.example.someterm", focus: .terminal))
    }
}
