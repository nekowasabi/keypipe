import XCTest

let repositoryRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

func swiftFiles(in directory: String) throws -> [(file: String, text: String)] {
    let root = repositoryRoot.appendingPathComponent(directory)
    return try FileManager.default.subpathsOfDirectory(atPath: root.path)
        .filter { $0.hasSuffix(".swift") }.sorted()
        .map { path in
            (
                "\(directory)/\(path)",
                try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            )
        }
}

final class SourceCheckTests: XCTestCase {
    func testProductCodeIsUsedByProductCode() throws {
        let sources = try swiftFiles(in: "Sources")
        XCTAssertFalse(sources.isEmpty)
        for unused in unusedDeclarations(sources) {
            XCTFail(
                "\(unused.file):\(unused.line): nothing in Sources/ uses `\(unused.name)`. "
                    + "Delete it, or move it into the test file under Tests/keypipeTests/ that uses it."
            )
        }
    }

    func testUnusedDeclarationsAreFound() {
        let source = """
            // helper in a comment is no use
            let note = "helper in a string is no use"
            struct Conditions {
                var terms: [Int]
                var hasSlowTerm: Bool { !terms.isEmpty }
            }
            enum Cost: Int { case structural, cheap }
            func matches(_ c: Conditions) -> Bool { c.terms.isEmpty }
            func select(_ c: [Conditions]) -> Conditions? { c.first { matches($0) } }
            func helper() {}
            func used(_ c: Conditions) -> String { "\\(c.terms.count) \\(Cost.structural)" }
            if let bound = Optional(1) { print(bound) }
            print(note, used(Conditions(terms: [])))
            """
        XCTAssertEqual(
            unusedDeclarations([("a.swift", source)]).map(\.name),
            ["hasSlowTerm", "cheap", "matches", "select", "helper"])
    }

    func testVerifyScriptsRunCodeAndUseMakeLint() throws {
        let root = repositoryRoot.appendingPathComponent(".claude/skills")
        let scripts = try FileManager.default.subpathsOfDirectory(atPath: root.path)
            .filter { $0.hasSuffix(".sh") }.sorted()
        XCTAssertFalse(scripts.isEmpty)
        for path in scripts {
            let text = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            for problem in scriptProblems(text, file: ".claude/skills/\(path)") {
                XCTFail(problem)
            }
        }
    }

    func testScriptProblemsAreFound() {
        for bad in [
            #"if command -v swift-format >/dev/null 2>&1; then"#,
            #"elif swift format --version >/dev/null 2>&1; then FORMAT="swift format""#,
            #"if grep -rlq 'TriggerMatcher\|func feed' Sources/ 2>/dev/null; then"#,
            #"grep -q 'Engine(' "$REPO/Sources/keypipe/main.swift""#,
        ] {
            XCTAssertEqual(scriptProblems(bad, file: "v.sh").count, 1, bad)
        }
        for good in [
            #"check "R1c swift-format lint" "make -s -C '$REPO' lint > '$EV/lint.log' 2>&1""#,
            #"grep -q 'keypipe started' "$EV/daemon.log""#,
            #"# grep -q Engine Sources/"#,
        ] {
            XCTAssertEqual(scriptProblems(good, file: "v.sh"), [], good)
        }
    }

    func testTheDaemonHasNoMenuBar() throws {
        for source in try swiftFiles(in: "Sources") {
            for token in tokenize(source.text)
            where ["NSStatusItem", "NSStatusBar"].contains(token.text) {
                XCTFail(
                    "\(source.file):\(token.line): keypipe has no menu bar. Show status with `FiredHUD` in Sources/keypipe/MacDesktop.swift or `notifyUser` instead of `\(token.text)`."
                )
            }
        }
    }
}
