import XCTest

@testable import keypipe

/// The built `keypipe`, run the way the zsh widget and voice-switch run it.
struct KeypipeRun {
    var status: Int32
    var out: String
    var err: String

    static let binary: URL = {
        var directory = Bundle(for: InvocationTests.self).bundleURL
        while directory.path != "/" {
            let candidate = directory.appendingPathComponent("keypipe")
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
                !isDirectory.boolValue
            {
                return candidate
            }
            directory.deleteLastPathComponent()
        }
        fatalError("no keypipe binary above \(Bundle(for: InvocationTests.self).bundlePath)")
    }()

    init(_ arguments: [String], stdin: String = "", env: [String: String] = [:]) throws {
        let process = Process()
        process.executableURL = Self.binary
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(env) { _, new in new }
        let (input, output, errors) = (Pipe(), Pipe(), Pipe())
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        // Why: waitUntilExit polls a run loop and added about 0.2 s to every spawn.
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()
        input.fileHandleForWriting.write(Data(stdin.utf8))
        try input.fileHandleForWriting.close()
        out = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        err = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        exited.wait()
        status = process.terminationStatus
    }
}

final class InvocationTests: XCTestCase {
    private var directory: URL!
    private var missing: String { directory.appendingPathComponent("missing.json").path }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func write(_ json: String) throws -> String {
        let path = directory.appendingPathComponent("config.json").path
        try json.write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    private func refusal(_ arguments: [String]) -> String? {
        do {
            _ = try Invocation.parse(arguments)
            return nil
        } catch {
            return "\(error)"
        }
    }

    func testABadCommandLineExitsTwoBeforeTheConfigIsRead() throws {
        let cases: [([String], String)] = [
            (["--hepl"], "unknown argument --hepl"),
            (["--smoke-feed"], "--smoke-feed needs a value"),
            (["--config", missing], "--config given twice"),
            (["--report"], "--report needs --line or --rule"),
            (["--app", "com.example"], "--app needs --line or --rule"),
            (["--context", "c.json"], "--context needs --smoke-feed or --feed-stdin"),
            (["--line", ""], "--line needs a trigger"),
            (["--rule", ""], "--rule needs a name"),
            (
                ["--smoke-feed", "@@@", "--smoke-hotkey", "ctrl+"],
                "--smoke-hotkey: empty hotkey key"
            ),
            (["--triggers", "--feed-stdin"], "pick one mode, got --triggers --feed-stdin"),
            (
                ["--line", "@@@", "--smoke-hotkey", "ctrl+@"],
                "pick one mode, got --line --smoke-feed"
            ),
        ]
        for (arguments, reason) in cases {
            let run = try KeypipeRun(["--config", missing] + arguments)
            XCTAssertEqual(run.status, 2, "\(arguments) must exit 2 before the config is read")
            XCTAssertTrue(
                run.err.hasPrefix("keypipe: \(reason)\nusage: keypipe"), "\(arguments): \(run.err)")
        }
    }

    func testEveryFlagIsCheckedByTheSameRules() {
        func sample(_ flag: Flag) -> [String] {
            switch flag.value {
            case .none: return [flag.rawValue]
            case .text, .nonempty: return [flag.rawValue, "x"]
            case .hotkey: return [flag.rawValue, "ctrl+x"]
            }
        }
        func starter(_ mode: Mode) -> [String] {
            sample(
                Flag.allCases.first {
                    if case .starts(mode) = $0.role { return true }
                    return false
                }!)
        }
        for flag in Flag.allCases {
            var valid = sample(flag)
            if case .modifies(let owners) = flag.role {
                XCTAssertNotNil(refusal(valid), "\(flag.rawValue) alone")
                for owner in owners {
                    XCTAssertNil(refusal(valid + starter(owner)), "\(flag.rawValue) \(owner)")
                }
                valid = starter(owners[0]) + valid
            }
            XCTAssertNil(refusal(valid), "\(valid)")
            XCTAssertNotNil(refusal(valid + sample(flag)), "\(flag.rawValue) twice")
            if sample(flag).count == 2 {
                XCTAssertNotNil(refusal([flag.rawValue]), "\(flag.rawValue) without a value")
            }
            if case .nonempty = flag.value {
                XCTAssertNotNil(refusal([flag.rawValue, ""]), "\(flag.rawValue) empty")
            }
            if case .starts(let mode) = flag.role {
                for other in Mode.allCases where other != mode {
                    XCTAssertNotNil(refusal(valid + starter(other)), "\(valid) with \(other)")
                }
            }
        }
    }

    func testAcceptedCommandLines() throws {
        let hotkey = try Hotkey.parse("ctrl+@")
        let cases: [([String], Invocation)] = [
            ([], .configured(config: nil, .daemon)),
            (["--config", "c"], .configured(config: "c", .daemon)),
            (["--help"], .help),
            (["-h"], .help),
            (["--job"], .job),
            (["--probe"], .probe),
            (["--selection-context"], .selectionContext),
            (["--triggers"], .configured(config: nil, .triggers)),
            (
                ["--line", "--report"],
                .configured(config: nil, .bridge(.trigger("--report"), app: nil, report: false))
            ),
            (
                ["--report", "--rule", "r", "--app", "a"],
                .configured(config: nil, .bridge(.rule("r"), app: "a", report: true))
            ),
            (
                ["--context", "x", "--smoke-feed", "ab", "--smoke-hotkey", "control+@"],
                .configured(config: nil, .smoke(context: "x", keys: "ab", hotkey: hotkey))
            ),
            (
                ["--smoke-hotkey", "ctrl+@"],
                .configured(config: nil, .smoke(context: nil, keys: "", hotkey: hotkey))
            ),
            (
                ["--feed-stdin", "--context", "x"],
                .configured(config: nil, .feedStdin(context: "x"))
            ),
        ]
        for (arguments, expected) in cases {
            XCTAssertEqual(try Invocation.parse(arguments), expected, "\(arguments)")
        }
    }

    func testTheBinaryRunsEachConfiguredMode() throws {
        let config = try write(
            #"{"rules":[{"name":"up","trigger":"@@@","when":{"focus":"textField"},"transform":"tr a-z A-Z","output":"replaceInput"}]}"#
        )
        let context = directory.appendingPathComponent("context.json").path
        try #"{"focusIsTextField":true,"fieldText":"hi"}"#.write(
            toFile: context, atomically: true, encoding: .utf8)
        func run(_ arguments: [String], _ stdin: String = "hi") throws -> KeypipeRun {
            try KeypipeRun(["--config", config] + arguments, stdin: stdin)
        }

        XCTAssertEqual(try run(["--triggers"]).out, "@@@\n")
        let line = try run(["--line", "@@@", "--app", "a"])
        XCTAssertEqual([line.status.description, line.out], ["0", "HI"])
        let miss = try run(["--line", "--report", "--app", "a"])
        XCTAssertEqual([miss.status.description, miss.out], ["2", ""])
        XCTAssertTrue(miss.err.contains("keypipe nomatch --report"), miss.err)
        let report = try run(["--rule", "up", "--app", "a", "--report"])
        XCTAssertEqual(report.status, 0)
        XCTAssertTrue(report.out.contains(#""outcome":"replaced""#), report.out)
        let unknown = try run(["--rule", "nope", "--report"])
        XCTAssertEqual([unknown.status.description, unknown.out], ["2", ""])
        XCTAssertTrue(
            try run(["--context", context, "--smoke-feed", "@@@"]).out.contains(#""HI""#))
        XCTAssertTrue(
            try run(["--context", context, "--feed-stdin"], "@@@").out.contains(#""HI""#))
        XCTAssertEqual(try KeypipeRun(["--config", missing, "--rule", "up"]).status, 1)
    }
}
