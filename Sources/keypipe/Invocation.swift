import Foundation

let usage = """
    usage: keypipe [--config FILE]                          run the daemon (macOS)
           keypipe [--config FILE] --line TRIGGER [--app BUNDLE_ID] [--report] < line
           keypipe [--config FILE] --rule NAME [--app BUNDLE_ID] [--report] < input
           keypipe [--config FILE] --triggers
           keypipe [--config FILE] [--context FILE] --smoke-feed KEYS [--smoke-hotkey CHORD]
           keypipe [--config FILE] [--context FILE] --feed-stdin
           keypipe --probe
           keypipe --selection-context                    links and page of the copied selection
    """

struct UsageError: Error, Equatable, CustomStringConvertible {
    var reason: String
    var description: String { reason }
}

/// Everything a command line can ask for. main.swift switches over it, so a new case does not
/// compile until it is handled, and no unparsed flag or value reaches the code that runs it.
enum Invocation: Equatable {
    case help
    case job
    case probe
    case selectionContext
    case configured(config: String?, Command)
}

/// The modes that read the config.
enum Command: Equatable {
    case daemon
    case triggers
    case bridge(Target, app: String?, report: Bool)
    case smoke(context: String?, keys: String, hotkey: Hotkey?)
    case feedStdin(context: String?)

    enum Target: Equatable {
        case trigger(String)
        case rule(String)
    }

    var context: String? {
        switch self {
        case .smoke(let context, _, _), .feedStdin(let context): return context
        case .daemon, .triggers, .bridge: return nil
        }
    }
}

/// Declaration order is the order in which `pick one mode` lists them.
enum Mode: String, CaseIterable {
    case job = "--job"
    case probe = "--probe"
    case triggers = "--triggers"
    case line = "--line"
    case rule = "--rule"
    case smoke = "--smoke-feed"
    case feedStdin = "--feed-stdin"
    case selectionContext = "--selection-context"
}

/// The one table of flags. A new flag is one case here and one line each in `role` and `value`.
enum Flag: String, CaseIterable {
    case config = "--config"
    case report = "--report"
    case app = "--app"
    case context = "--context"
    case job = "--job"
    case probe = "--probe"
    case triggers = "--triggers"
    case line = "--line"
    case rule = "--rule"
    case smokeFeed = "--smoke-feed"
    case smokeHotkey = "--smoke-hotkey"
    case feedStdin = "--feed-stdin"
    case selectionContext = "--selection-context"

    enum Role {
        case global
        case starts(Mode)
        case modifies([Mode])
    }

    enum Value {
        case none
        case text
        case nonempty(String)
        case hotkey
    }

    var role: Role {
        switch self {
        case .config: return .global
        case .report, .app: return .modifies([.line, .rule])
        case .context: return .modifies([.smoke, .feedStdin])
        case .job: return .starts(.job)
        case .probe: return .starts(.probe)
        case .triggers: return .starts(.triggers)
        case .line: return .starts(.line)
        case .rule: return .starts(.rule)
        case .smokeFeed, .smokeHotkey: return .starts(.smoke)
        case .feedStdin: return .starts(.feedStdin)
        case .selectionContext: return .starts(.selectionContext)
        }
    }

    var value: Value {
        switch self {
        case .config, .app, .context, .smokeFeed: return .text
        case .line: return .nonempty("a trigger")
        case .rule: return .nonempty("a name")
        case .smokeHotkey: return .hotkey
        case .report, .job, .probe, .triggers, .feedStdin, .selectionContext: return .none
        }
    }
}

extension Invocation {
    /// `arguments` excludes the program name.
    static func parse(_ arguments: [String]) throws -> Invocation {
        var given: [Flag: String] = [:]
        var hotkey: Hotkey?
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            if argument == "--help" || argument == "-h" { return .help }
            guard let flag = Flag(rawValue: argument) else {
                throw UsageError(reason: "unknown argument \(argument)")
            }
            // Why: which of two values wins is a guess either way; nothing passes a flag twice.
            guard given[flag] == nil else { throw UsageError(reason: "\(argument) given twice") }
            if case .none = flag.value {
                given[flag] = ""
                continue
            }
            guard let value = rest.popFirst() else {
                throw UsageError(reason: "\(argument) needs a value")
            }
            switch flag.value {
            case .none, .text: break
            case .nonempty(let what):
                guard !value.isEmpty else { throw UsageError(reason: "\(argument) needs \(what)") }
            case .hotkey:
                do { hotkey = try Hotkey.parse(value) } catch {
                    guard case ConfigError.invalid(let detail) = error else {
                        throw UsageError(reason: "\(argument): \(error)")
                    }
                    throw UsageError(reason: "\(argument): \(detail)")
                }
            }
            given[flag] = value
        }

        let present = Flag.allCases.filter { given[$0] != nil }
        let started = present.compactMap { flag -> Mode? in
            if case .starts(let mode) = flag.role { return mode }
            return nil
        }
        let modes = Mode.allCases.filter(started.contains)
        for flag in present {
            guard case .modifies(let owners) = flag.role else { continue }
            guard owners.contains(where: modes.contains) else {
                let names = owners.map(\.rawValue).joined(separator: " or ")
                throw UsageError(reason: "\(flag.rawValue) needs \(names)")
            }
        }
        guard modes.count <= 1 else {
            throw UsageError(
                reason: "pick one mode, got \(modes.map(\.rawValue).joined(separator: " "))")
        }

        func configured(_ command: Command) -> Invocation {
            .configured(config: given[.config], command)
        }
        func bridge(_ target: Command.Target) -> Invocation {
            configured(.bridge(target, app: given[.app], report: given[.report] != nil))
        }
        guard let mode = modes.first else { return configured(.daemon) }
        switch mode {
        case .job: return .job
        case .probe: return .probe
        case .selectionContext: return .selectionContext
        case .triggers: return configured(.triggers)
        case .line: return bridge(.trigger(given[.line, default: ""]))
        case .rule: return bridge(.rule(given[.rule, default: ""]))
        case .smoke:
            return configured(
                .smoke(
                    context: given[.context], keys: given[.smokeFeed, default: ""],
                    hotkey: hotkey))
        case .feedStdin: return configured(.feedStdin(context: given[.context]))
        }
    }
}
