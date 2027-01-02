import XCTest

@testable import keypipe

/// A claim the docs make about the code. `pattern` has one capture group per expected value.
struct DocClaim {
    var file: String
    var pattern: String
    var expected: [String]
    /// When set, the single capture group is a list and must name exactly these words.
    var list: [String]? = nil
}

private func code(_ ending: Ending) -> String { String(ending.code) }

func contractClaims(outcomes: [String]) -> [DocClaim] {
    let gates = FireResult.Gate.allCases.map(\.rawValue)
    let stages = FireResult.Stage.allCases.map(\.rawValue)
    let (en, ja, design) = ("README.md", "README.ja.md", "docs/design/context-rules.md")
    return [
        DocClaim(
            file: en,
            pattern:
                #"Exit (\d+) matched[;,] (\d+) nothing ran.*?or a bad argument.*?; (\d+) invalid config"#,
            expected: [code(.matched), code(.nothingRan), code(.badConfig)]),
        DocClaim(
            file: en, pattern: #"a gate stopped it: (.*?), or a fact"#, expected: [], list: gates),
        DocClaim(
            file: en,
            pattern:
                #"exit (\d+) whenever a report was written \((\d+) for a bad config, (\d+) for a bad argument"#,
            expected: [code(.reported), code(.badConfig), code(.badArgument)]),
        DocClaim(
            file: en,
            pattern:
                #"an empty rule name exits (\d+) before loading the config\. An unknown name exits (\d+) after loading.*?with exit (\d+)\. Without `--report`, a hit exits (\d+) and a blocked or nonmatching fire exits (\d+)"#,
            expected: [
                code(.badArgument), code(.unknownRule), code(.badConfig), code(.matched),
                code(.nothingRan),
            ]),
        DocClaim(
            file: en, pattern: #"`reason` \((.*?)\)"#, expected: [], list: gates),
        DocClaim(file: en, pattern: #"`stage` \((.*?)\)"#, expected: [], list: stages),
        DocClaim(
            file: en, pattern: #"\| `outcome` \| Meaning \| Extra keys \|(.*?)Every line carries"#,
            expected: [], list: outcomes),
        DocClaim(
            file: ja,
            pattern: #"終了コードは一致(\d+)、何も走らなかったとき.*?と引数の不正.*?は(\d+).*?設定不正(\d+)"#,
            expected: [code(.matched), code(.nothingRan), code(.badConfig)]),
        DocClaim(
            file: ja, pattern: #"ゲートで止まった:(.*?)、"#, expected: [], list: gates),
        DocClaim(
            file: ja,
            pattern: #"終了コードは書けたら(\d+)、設定不正なら(\d+)、引数の不正か名前の無いルールなら(\d+)"#,
            expected: [code(.reported), code(.badConfig), code(.badArgument)]),
        DocClaim(
            file: ja,
            pattern:
                #"設定読み込み前に終了コード(\d+)。名前が無ければ読み込み後に終了コード(\d+).*?不正な設定は終了コード(\d+).*?一致は(\d+)、ブロックや不一致は(\d+)"#,
            expected: [
                code(.badArgument), code(.unknownRule), code(.badConfig), code(.matched),
                code(.nothingRan),
            ]),
        DocClaim(
            file: ja, pattern: #"`outcome`は(.*?)のどれか"#, expected: [], list: outcomes),
        DocClaim(
            file: design,
            pattern:
                #"`--line`と`--rule`の終了コードは、一致(\d+)、何も走らなければ(\d+)、設定不正(\d+)、引数の不正.*?(\d+)。`--report`付きは報告を書けたら(\d+)"#,
            expected: [
                code(.matched), code(.nothingRan), code(.badConfig), code(.badArgument),
                code(.reported),
            ]),
        DocClaim(
            file: design,
            pattern:
                #"複数モードは設定読み込み前に終了コード(\d+)。名前が見つからなければ読み込み後に終了コード(\d+).*?不正な設定の終了コード(\d+).*?一致が(\d+)、ブロックや不一致が(\d+)"#,
            expected: [
                code(.badArgument), code(.unknownRule), code(.badConfig), code(.matched),
                code(.nothingRan),
            ]),
        DocClaim(
            file: design, pattern: #"`blocked`の理由は(.*?)。"#, expected: [], list: gates),
    ]
}

/// The problems with `claim` in `text`; empty when the doc agrees with the code.
func check(_ claim: DocClaim, in text: String) -> [String] {
    // Why: Japanese lines wrap anywhere, so a break there stands for no space.
    let flat = text.split(whereSeparator: \.isWhitespace).joined(
        separator: claim.file == "README.md" ? " " : "")
    let regex = try! NSRegularExpression(pattern: claim.pattern)
    let fix =
        "Update \(claim.file) to match `Ending` in Sources/keypipe/Report.swift and `FireResult` in Sources/keypipe/Engine.swift."
    guard let match = regex.firstMatch(in: flat, range: NSRange(flat.startIndex..., in: flat))
    else {
        return ["\(claim.file): no passage matches /\(claim.pattern)/. \(fix)"]
    }
    let found = (1..<match.numberOfRanges).map {
        String(flat[Range(match.range(at: $0), in: flat)!])
    }
    guard let list = claim.list else {
        return found == claim.expected
            ? []
            : [
                "\(claim.file): /\(claim.pattern)/ states \(found), the code uses \(claim.expected). \(fix)"
            ]
    }
    let words = Set(listedWords(found[0]))
    return words == Set(list)
        ? []
        : [
            "\(claim.file): /\(claim.pattern)/ lists \(words.sorted()), the code has \(list.sorted()). \(fix)"
        ]
}

/// The first cell of each table row, or else every word of a plain list.
private func listedWords(_ passage: String) -> [String] {
    guard passage.contains("| --- |") else {
        let word = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz-")
        return passage.components(separatedBy: word.inverted).filter { !$0.isEmpty }
    }
    let cells = passage.components(separatedBy: "|").map {
        $0.trimmingCharacters(in: .whitespaces)
    }
    return stride(from: 5, to: cells.count, by: 4).map {
        cells[$0].trimmingCharacters(in: CharacterSet(charactersIn: "`"))
    }
}

final class ContractDocTests: XCTestCase {
    func testDocsStateTheExitCodesAndReasonsTheCodeUses() throws {
        let outcomes = try String(contentsOf: ReportTests.fixture, encoding: .utf8)
            .split(separator: "\n").map { line -> String in
                let object = try JSONSerialization.jsonObject(with: Data(line.utf8))
                return (object as! [String: Any])["outcome"] as! String
            }
        for claim in contractClaims(outcomes: Array(Set(outcomes))) {
            let text = try String(
                contentsOf: repositoryRoot.appendingPathComponent(claim.file), encoding: .utf8)
            for problem in check(claim, in: text) { XCTFail(problem) }
        }
    }

    func testAStaleClaimIsReported() {
        let list = DocClaim(
            file: "README.md", pattern: "reasons: (.*)", expected: [], list: ["a", "b"])
        XCTAssertEqual(check(list, in: "reasons: `b`, `a`"), [])
        XCTAssertEqual(check(list, in: "reasons: `a`").count, 1)
        let codes = DocClaim(file: "README.md", pattern: "exits (\\d+)", expected: ["2"])
        XCTAssertEqual(check(codes, in: "exits\n2"), [])
        XCTAssertEqual(check(codes, in: "exits 1").count, 1)
        XCTAssertEqual(check(codes, in: "nothing").count, 1)
    }
}
